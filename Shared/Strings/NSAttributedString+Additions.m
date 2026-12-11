//
// --------------------------------------------------------------------------
// NSAttributedString+Additions.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2021
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import "NSAttributedString+Additions.h"
#import <Cocoa/Cocoa.h>
#import "MFLoop.h"
#import "NSString+Steganography.h"
#import "NSDictionary+Additions.h"
#import "NSArray+Additions.h"

#if IS_MAIN_APP
#import "Mac_Mouse_Fix-Swift.h"
#endif

#if IS_HELPER
#import "Mac_Mouse_Fix_Helper-Swift.h"
#endif

@implementation NSAttributedString (Additions)

#pragma mark Formatting

+ (instancetype) attributedStringWithAttributedFormat: (NSAttributedString *)format args: (NSAttributedString *__strong _Nullable [_Nonnull])args argcount: (int)argcount {
    
    /// Replaces occurences of %@ in the attributedString with the args
    ///     Usage tip:                  Use the `astringf()` macro which wraps this.
    ///     Also see:                     lib function `initWithFormat:options:locale:` (Only available on macOS 12.0)
    ///     Optimization idea:      We could also make an attributed variant of -[NSArray componentsJoinedByString:] if this is too slow
    ///     Implementation note: We're using a C array instead of NSArray to not crash when an arg is nil.
    ///         We currently map nil to @"", unlike native string formatting which maps to @"(null)" IIRC. Not sure this makes sense. [Sep 2025]
    ///         Swift note: The C array makes this a bit annoying to call from Swift. Should probably create a convenience wrapper if we use it more from Swift.
    
    /// Early return
    if (argcount == 0)                return [format mutableCopy];
    if ([format.string isEqual: @""]) return [format mutableCopy];
    
    /// Find all format specifiers
    auto searchRange = NSMakeRange(0, [format length]);
    auto *formatSpecifierRanges = [NSMutableData new]; /// Using NSMutableData to store NSRanges instead of NSMutableArray cause it's faster maybe? [Sep 2025]
    int i;
    for (i = 0; ; i++) {
        NSRange formatSpecifierRange = [[format string] rangeOfString: @"%@" options: 0 range: searchRange]; /// Find the next format specifier to replace
        if (formatSpecifierRange.location == NSNotFound) break;
        [formatSpecifierRanges appendBytes: &formatSpecifierRange length: sizeof(NSRange)]; /// Store found range
        searchRange = NSMakeRange(NSMaxRange(formatSpecifierRange), [format length] - NSMaxRange(formatSpecifierRange)); /// Update searchRange
    }
    
    if (i != argcount) {
        mfassert(false, "attributedStringWithAttributedFormat: Number of format specifiers (%d) doesn't match number of args (%d)\nformat:\n%@", i, argcount, format);
        i = MIN(i, argcount);
    }
    
    /// Get mutable copy of format
    ///     On Ventura Beta, `[format mutableCopy]` returns creates unreadable data, if format is an empty string.
    NSMutableAttributedString *mutableFormat = [format mutableCopy];
    
    /// Replace
    ///     Note: [Sep 2025] We replace in a second pass after finding the formatSpecifiers, so we don't replace formatSpecifiers *contained inside* the replacement strings.
    int offset = 0;
    loopc(j, i) {
        auto replaceRange = ((NSRange *)[formatSpecifierRanges bytes])[j];
        replaceRange.location += offset; /// This converts signed to unsigned, which I'd expect to underflow, but somehow works correctly in my godbolt testing. (Also see `Clang Diagnostic Flags - Sign.md`)
        [mutableFormat replaceCharactersInRange: replaceRange withAttributedString: args[j] ?: [@"" attributed]];
        offset += [args[j] length] - replaceRange.length;
    }
    
    /// Return
    return mutableFormat;
}

#pragma mark Split string

- (NSMutableArray<NSAttributedString *> *) split: (NSString *)separator maxSplit: (int)maxSplit {
    
    /// Overview: Like `-[NSString componentsSeparatedByString:]`, but for NSAttributedString and the API is a bit more like Python's `str.split()`
    /// Question: Is it a good idea to make the method name shorter and more Python-y instead of following the verbose naming scheme of the other methods? [Sep 2025]
    /// Usage:
    ///     Pass in -1 for maxSplit to turn it off.
    
    auto result = [NSMutableArray new];
    
    auto restRange = NSMakeRange(0, [self length]);
    
    for (int split = 1; ; split++) {
        
        if (maxSplit > 0)
            if (split > maxSplit)
                break;
        
        auto separatorRange = [[self string] rangeOfString: separator
                                             options:       0          /// Could use `NSRegularExpressionSearch`? But we don't need that right now.
                                             range:         restRange
                                             locale:        nil];
        
        if (separatorRange.location == NSNotFound) break;
        
        [result addObject: [self attributedSubstringFromRange: NSMakeRange(restRange.location, separatorRange.location - restRange.location)]];
        
        restRange = NSMakeRange(NSMaxRange(separatorRange), self.length - NSMaxRange(separatorRange));
    }
    [result addObject: [self attributedSubstringFromRange: restRange]];
    
    return result;
}

#pragma mark Determine size

- (NSSize) sizeAtMaxWidth: (CGFloat)maxWidth {
    
    /// Just call `boundingRectWithSize:`
    ///     We used to use much more complicated TextKit 1 and TextKit 2 implementations, but then we noticed:
    ///         """The `FB21078671` workaround in `ToastController.m` only works by using `boundingRectWithSize:` instead of the `TextKit 2 implementation`""" [Dec 2026]
    ///         And replaced it with `boundingRectWithSize:`
    ///     `boundingRectWithSize:` has been working fine ever since. (since `[Nov 2025]`) (Now is `[Dec 2026]`)
    ///     I'm not sure why we ever made it so complicated. I think I got it from StackOverflow. Maybe weird issues like color and font attributes needing to be set for measurements to work confused me (See`fillOutBaseAttributes:` [Dec 2026])
    {
        auto size = [self boundingRectWithSize: NSMakeSize(maxWidth, CGFLOAT_MAX)
                          options:              NSStringDrawingUsesLineFragmentOrigin
                          context:              nil].size;
        
        return (NSSize) { ceil(size.width), ceil(size.height) }; /// Docs say to apply ceil before applying this to a view.
    }
}

#pragma mark Attachment fallback

- (NSString *) stringWithAttachmentDescriptions {
    /// NSStrings can't display attachments. This method inserts a description of the attachment where the attachment would be in the attributedString.
    ///     Can't override `- string` for some reason. Probably bc `- string` is already declared in another category or sth
    
    NSMutableString *result = [NSMutableString string];
    
    NSUInteger i = 0;
    while (true) {
        if (i >= self.length) break;
        
        NSRange range;
        NSDictionary<NSAttributedStringKey, id> *attributes = [self attributesAtIndex:i effectiveRange:&range];
        NSTextAttachment *attachment = attributes[NSAttachmentAttributeName];
        if (attachment != nil) {
            NSString *description = attachment.image.accessibilityDescription;
            if (description != nil) {
                [result appendString:description];
            }
        } else {
            NSString *substring = [self attributedSubstringFromRange:range].string;
            [result appendString:substring];
        }
        i = NSMaxRange(range);
    }
    
    return result;
}

#pragma mark - Attributes

#if 0 /// [Dec 2026] Ended up unused. Possibly useful to figure new `MFAttributedStringPath`s, but that's rare, I guess.
+ (NSDictionary *) mf_unwrappedAttributes: (NSDictionary *)attributes { /// Debugging helper - Converts string attributes into a big nested array/dict where you can see the keypaths that go into the Font/ParagraphStyle (You can then use these same keypaths to manipulate nested stuff with our other `setValue:forAttributePath:` functions [Dec 2026])
    
    NSMutableDictionary *result = [NSMutableDictionary new];
    for (NSString *key in attributes) {
        id obj = [attributes objectForKey: key];
        if (isclass(obj, NSFont))
            [result setObject: [[obj fontDescriptor] fontAttributes] forKey: key];
        else if (isclass(obj, NSParagraphStyle)) {
            
            /// Create a dictionary containing the properties of the `NSParagraphStyle`
            ///     Props work better than ivars since ivars have a nested helper object, while props are flat. I think there's like one piece of state that is accessed through method with arg instead of prop. Probably doesn't matter. [Dec 2026]
            NSMutableDictionary *propDict;
            {
                NSArray *blacklist = @[@"debugDescription", @"description", @"superclass", @"hash"];
                
                NSMutableArray *propNames = [NSMutableArray new];
                {
                    for (Class cls = [obj class]; (cls && cls != [NSObject class]); cls = class_getSuperclass(cls)) {
                        objc_property_t *props = class_copyPropertyList(cls, NULL);
                        if (props) for (int i = 0; props[i]; i++) {
                            NSString *propName = @(property_getName(props[i]) ?: "");
                            if ([blacklist containsObject: propName]) continue;
                            [propNames addObject: propName];
                        }
                        free(props);
                    }
                }
                
                propDict = [NSMutableDictionary new];
                for (id propName in propNames) {
                    id value = [obj valueForKey: propName];
                    [propDict setObject: (value ?: [NSNull null]) forKey: propName]; /// NSNull I guess we include it so we can see all the props for debugging/inspection? [Dec 2026]
                }
            }
        
            [result setObject: propDict forKey: key];
        }
        else {
            [result setObject: obj forKey: key];
        }
    }
    return result;
}
#endif

@end


@implementation NSMutableAttributedString (Additions)
        
    #pragma mark - Manipulating string attributes
    
    /// `_fallbackFontWithSize()` - Default to system font
    ///     Overview:
    ///         We manipulate fonts by converting them to `fontAttributes` dictionary, then changing the entries, and then converting back to font.
    ///         Empty attributes dict produces Helvetica at size 12.0 instead of the default system font.
    ///         Therefore we use systemFont's attributes as fallback [Dec 2026]
    ///         The system font's attributes have two entries:  `NSFontSizeAttribute` and `@"NSCTFontUIUsageAttribute"`
    ///             `@"NSCTFontUIUsageAttribute"` is a weird private thing that seems to encapsulate both weight and font name/family.
    ///             Caveats: Earlier tests say that with `@"NSCTFontUIUsageAttribute"` present you cannot override the fontName/family, but we don't use any other fonts so this doesn't matter. [Dec 2026]
    #define _fallbackFontWithSize(size) [NSFont systemFontOfSize: (size)]
    #define _fallbackParagraphStyle()   [NSParagraphStyle defaultParagraphStyle]
    
    - (void) setValue: (id)attributeValue forAttributePath: (MFAttributedStringPath *)keys {
        [self setValue: attributeValue forAttributePath: keys range: NSMakeRange(0, [self length])] ;
    }
    - (void) setValue: (id)attributeValue forAttributePath: (MFAttributedStringPath *)keys substring: (NSString *)substring {
        [self setValue: attributeValue forAttributePath: keys range: [[self string] rangeOfString: substring]] ;
    }
    - (void) setValue: (id)newAttributeValue forAttributePath: (MFAttributedStringPath *)keys range: (NSRange)range {
        
        NSString *keypathString = [keys componentsJoinedByString: @"."];
        NSString *firstKey = [keys firstObject];
        NSArray *subkeys = [keys count] <= 1 ? nil : [keys subarrayFromIndex: 1];
        NSString *subkeypath = [subkeys componentsJoinedByString: @"."];
        
        /// Mark any attributes set through this API as 'intentional' -> they won't get overridden when using the `asBase` methods [Dec 2026]
        [self enumerateAttribute: @"MFIntentionalAttributes" inRange: range options: 0 usingBlock: ^(NSMutableDictionary *intentionalAttributes, NSRange range, BOOL *stop) {
            NSMutableDictionary *d = [intentionalAttributes mutableCopy] ?: [NSMutableDictionary new];
            [d setObject: newAttributeValue forKey: keys]; /// Using the key-array as a key here is a bit weird and doesn't display nicely in debug prints. Should probably use `[keys componentsJoinedByString: @"."]` [Dec 2026]
            [self addAttribute: @"MFIntentionalAttributes" value: d range: range]; /// We need to copy and re-add a new `intentionalAttributes` dict instance for every range, since otherwise we might affect characters outside the range, says Claude [Dec 2026]. At this point, just using `MFIntentionalAttributes_` as a key-prefix instead of a sub-dictionary might make more sense (and would probably be faster) [Dec 2026]
        }];
        
        [self enumerateAttribute: firstKey inRange: range options: 0 usingBlock: ^(id attributeValue, NSRange range, BOOL *stop) {
            
            id updatedAttributeValue = nil;
            
            if (![subkeys count])
                updatedAttributeValue = newAttributeValue;
            else {
                if (isclass(attributeValue, NSFont) || [firstKey isEqual: @"NSFont"] || [firstKey isEqual: @"NSOriginalFont"]) { /// Check for the known keys as well in case the `attributeValue` is nil
                    NSFont *font = attributeValue ?: _fallbackFontWithSize(0.0); /// Default to system font if these characters don't have a font at all, yet (Otherwise it will produce Helvetica) (Also see comments above `_fallbackFontWithSize` ([Dec 2026])
                    
                    if ([subkeys isEqual: @[NSFontTraitsAttribute, NSFontSymbolicTrait]]) {
                        /// Using `fontDescriptorWithSymbolicTraits:` seems to be necessary for `NSFontSymbolicTrait` to work? Not sure there's ever a reason to use it over `NSFontWeightTrait` etc. though. [Dec 2026]
                        mfassert(false, @"Currently unused, would need equivalent edge-case inside `fillOutBaseAttributes:` I think [Dec 2026]");
                        updatedAttributeValue = [NSFont fontWithDescriptor: [[font fontDescriptor] fontDescriptorWithSymbolicTraits: [newAttributeValue unsignedIntValue]] size: 0];
                    }
                    else {
                        NSMutableDictionary *fontAttributes = [[[font fontDescriptor] fontAttributes] mutableCopy];
                        [fontAttributes setObject: newAttributeValue forCoolKeyPath: subkeypath];
                        updatedAttributeValue = [NSFont fontWithDescriptor: [NSFontDescriptor fontDescriptorWithFontAttributes: fontAttributes] size: 0.0];
                    }
                }
                else if (isclass(attributeValue, NSParagraphStyle) || [firstKey isEqual: @"NSParagraphStyle"]) { /// Check for the known keys as well in case the `attributedValue` is nil. Also see the if-statements for `isclass(attributeValue, NSFont)` [Dec 2026]
                    NSMutableParagraphStyle *paragraphStyle = [attributeValue mutableCopy] ?: [_fallbackParagraphStyle() mutableCopy];
                    [paragraphStyle setValue: newAttributeValue forKeyPath: subkeypath];
                    updatedAttributeValue = paragraphStyle;
                }
                else {
                    mfassert(false, @"Value with unexpected class '%@' found for first key in of keypath '%@'", [attributeValue className], keypathString);
                }
            }
            
            if (updatedAttributeValue)
                [self addAttribute: [keys firstObject] value: updatedAttributeValue range: range];
        }];
    }
    
    
@end

#pragma mark - Fill out base attributes (`asBase` functions)

@implementation NSAttributedString (asBase)

    + (NSDictionary<NSAttributedStringKey, id> *) defaultAttributes { /// For use with `fillOutBaseAttributes:`
        
        /// Default attributes
        ///     Should match how (some?) AppKit views display the string anyways if no attributes are set on the string. [Dec 2026]
        ///     However, setting this is sometimes necessary because layout code won't work if the string doesn't have a font and a textColor attribute on every character.
        ///         See https://stackoverflow.com/questions/13621084/boundingrectwithsize-for-nsattributedstring-returning-wrong-size
        ///         Note: Does this (only?) affect our `-sizeAtMaxWidth:`? Should that method assert that font and textColor are available? [Dec 2026]
        
        return @{
            NSFontAttributeName:            _fallbackFontWithSize([NSFont systemFontSize]),
            NSForegroundColorAttributeName: [NSColor labelColor],
            //NSFontWeightTrait: @(NSFontWeightMedium),
        };
    }

    + (NSDictionary<NSAttributedStringKey, id> *) hintAttributes { /// For use with `fillOutBaseAttributes:`
        
        return @{
            NSFontAttributeName:            _fallbackFontWithSize([NSFont smallSystemFontSize]),
            NSForegroundColorAttributeName: [NSColor secondaryLabelColor],
            //NSFontWeightTrait: @(NSFontWeightRegular), /// Not sure whether to use medium or regular here ... Update: This is not at the right keypath, so this never took effect I'm pretty sure. Commenting it out for now [Dec 2026]
        };
    }

@end

@implementation NSMutableAttributedString (asBase)

    - (void) fillOutBaseAttributes: (NSDictionary<NSAttributedStringKey,id> *)baseAttributes {
        
        /// Create string by adding values from `baseAttributes`, without overriding any of the attributes we already (intentionally) set for `self` [Dec 2026]
        ///     On simplifying: [Dec 2026] This is kind of re-implementing some of `setValue:forAttributePath:` functionality. Maybe unifying on top of common primitives would simplify, but it's two methods, so it's ok. [Dec 2026]
    
        [self enumerateAttributesInRange: NSMakeRange(0, self.length) options: 0 usingBlock: ^(NSDictionary<NSAttributedStringKey,id> *attrs, NSRange range, BOOL *stop) {
            
            for (NSAttributedStringKey baseKey in baseAttributes) {
                id baseValue = [baseAttributes objectForKey: baseKey];
                
                /// HACK: Ignore `@"NSOriginalFont"` attribute [Dec 2026]
                ///     What this is: `@"NSOriginalFont"` This is a private attribute that apparently gets added when AppKit swaps out a Font for a fallback (says Claude) - I think we get this here when the `asBase` attributes come from IB. [Dec 2026]
                ///     Why we remove this (bug): We skip this because it causes a bug where `Buttons > Add Field Hint` looses markdown emphasis while fieldEditor is active in Arabic (ar). Claude says in this scenario AppKit uses `@"NSOriginalFont"` if available for some reason (which won't have the markdown emphasis for the bold words)
                ///     Doubts: Maybe we should only remove this for `Buttons > Add Field Hint` where the weird bug occurs instead of here in the central place? But I'm not aware of any benefits of keeping `@"NSOriginalFont"`. [Dec 2026]
                ///     A memory: I think I've also seen this or something like this in Hindi or some other scripts a while ago? Maybe something seen/addressed on the `claude-translation` branch? [Dec 2026]
                ///     Reproduction: [Dec 2026, macOS 27, Arabic, RTL (`-AppleLanguages "(ar)" -AppleTextDirection YES`)]
                ///     Credits: Claude Opus 5.5
                if ([baseKey isEqual: @"NSOriginalFont"]) continue;
                
                /// Collect explicitly ('intentionally') set attributes which have their keypaths matching or starting with `baseKey` (Which is the key we have a baseValue for that we might want to apply) [Dec 2026]
                NSMutableArray *intentionalAttributeKeypaths = [NSMutableArray new];
                for (MFAttributedStringPath *keypath in [attrs objectForKey: @"MFIntentionalAttributes"])
                    if ([[keypath firstObject] isEqual: baseKey])
                        [intentionalAttributeKeypaths addObject: keypath];
                
                if (isclass(baseValue, NSFont)) {
                    
                    /// Take the baseValue's fontAttributes
                    NSMutableDictionary *baseFontAttributes = [[[baseValue fontDescriptor] fontAttributes] mutableCopy];

                    /// Override the intentional attributes into the base fontAttributes
                    for (NSArray *keypath in intentionalAttributeKeypaths) {
                        mfassert([keypath count] > 1, @"Our code can't deal with setting the NSFont directly (We only set the 'leaf' attributes inside it) [Dec 2026]");
                        [baseFontAttributes setObject:       [[attrs objectForKey: @"MFIntentionalAttributes"] objectForKey: keypath]
                                            forCoolKeyArray: [keypath subarrayFromIndex: 1]];
                    }
                
                    /// Create a new font from the combined fontAttributes
                    NSFont *newFont = [NSFont fontWithDescriptor: [NSFontDescriptor fontDescriptorWithFontAttributes: baseFontAttributes] size: 0.0];
                    
                    /// Use the newFont for this range of the attributedString
                    [self addAttribute: baseKey value: newFont range: range];
                    
                }
                else if (isclass(baseValue, NSParagraphStyle)) {
                    
                    NSMutableParagraphStyle *newParagraphStyle = [baseValue mutableCopy];
                    
                    for (NSArray *keypath in intentionalAttributeKeypaths) {
                        mfassert([keypath count] > 1, @"Our code can't deal with setting the NSParagraphStyle directly (We only set the 'leaf' attributes inside it) [Dec 2026]");
                        [newParagraphStyle setValue:    [[attrs objectForKey: @"MFIntentionalAttributes"] objectForKey: keypath]
                                           forKeyPath:  [[keypath subarrayFromIndex: 1] componentsJoinedByString: @"."]];
                    }
                    [self addAttribute: baseKey value: newParagraphStyle range: range];
                }
                else {
                
                    /// Validate, the keypaths for this attribute are flat, not nested
                    mfassert(![intentionalAttributeKeypaths count] ||
                             ([intentionalAttributeKeypaths count] == 1 && [[intentionalAttributeKeypaths firstObject] count] == 1),
                             @"Found multiple/nested intentional keypath for class '%@' which was expected to be flat or whatever [Dec 2026]", [baseValue className]);
                        
                    /// If there is no 'intentional' value set for this `baseKey` yet, use the `baseValue`
                    ///     (Just checking for the real attribute would work the same, checking `intentionalAttributeKeypaths` is a bit of a weird indirection [Dec 2026])
                    if (![intentionalAttributeKeypaths count])
                        [self addAttribute: baseKey value: baseValue range: range];
            
                }
            }
        }];
    }

    void assignAttributedStringKeepingBase(NSAttributedString *_Nonnull *_Nonnull assignee, NSAttributedString *newValue) {
        
        /// This is meant for assigning attributed strings to interface elements whose text has been styled in IB already. And where we want to keep the style from IB as base
        
        /// There are some places where we still do this manually which we could replace with this. Search for "attributesAtIndex:" to find them.
        
        auto assigneeAttributes = [*assignee attributesAtIndex: 0 effectiveRange: NULL];
        NSMutableAttributedString *str = [newValue mutableCopy];
        
        [str fillOutBaseAttributes: assigneeAttributes];
        if ((0))                    /// Fill out base with default attributes just to be sure everything is filled out;
            [str fillOutBaseAttributes: [NSAttributedString defaultAttributes]]; /// Update: [Dec 2026] This overrides the other base attributes under our new mechanism since the 'base' attributes aren't considered `intentional` anymore, which I think probably makes sense overall
        
        *assignee = str;
    }

@end
