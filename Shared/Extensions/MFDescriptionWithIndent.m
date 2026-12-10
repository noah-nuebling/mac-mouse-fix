//
// --------------------------------------------------------------------------
// MFDescriptionWithIndent.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2026
// Licensed under Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

/// Goal: Describe Foundation collections with proper indentation.
///     (The SwitchMaster's logs were hard to read otherwise [Oct 2026])
/// Consideration: Should we swizzle `-description` / `descriptionWithLocale:indent:` to map to this? [Oct 2026]

#import "MFDescriptionWithIndent.h"

#define range(i, n) (int i = 0; i < (n); i++)

@implementation NSObject (MFDescriptionWithIndent)


    #define kIndentFirstLine 0

    static NSString *_stringByRepeatingChar(unichar c, int n) {
        unichar buf[n];
        for range(i, n) buf[i] = c;
        return [NSString stringWithCharacters: buf length: n];
    }
    - (NSString *) mf_descriptionWithIndent: (int)indent {

        /// Validate input
        if (indent < 0) indent = 0;

        /// Use native Cocoa, if possible
        if ([self respondsToSelector: @selector(descriptionWithLocale:indent:)])
            return [(id)self descriptionWithLocale: nil indent: (NSUInteger)indent/4];

        /// Fallback: Use `-description` and manually add indentation
        ///     This might be pretty slow. [Oct 2026]
        {
            NSString *description = [self description];

            /// Fastpath
            if (!indent) return description;
            bool hasLineBreaks = [description containsString: @"\n"];
            if (!kIndentFirstLine && !hasLineBreaks) return description;

            NSMutableString *result = [description mutableCopy];

            NSString *prefix = _stringByRepeatingChar(' ', indent);
            if (hasLineBreaks)
            [result replaceOccurrencesOfString: @"\n"
                    withString: [@"\n" stringByAppendingString: prefix]
                    options: NSLiteralSearch
                    range: NSMakeRange(0, result.length)];

            if (kIndentFirstLine) [result insertString: prefix atIndex: 0];

            return result;
        }
    }
@end

@implementation NSArray (MFDescriptionWithIndent)

    - (NSString *) mf_descriptionWithIndent: (int)indent {

        /// Validate input
        if (indent < 0) indent = 0;

        /// Declare result
        NSMutableString *result = [NSMutableString new];

        /// Indent first line
        NSString *prefix = _stringByRepeatingChar(' ', indent);
        if (kIndentFirstLine) [result appendString: prefix];

        /// Print empty on one line
        if (!self.count) { [result appendString: @"()"]; return result; }

        /// Print non-empty collection
        [result appendString: @"(\n"];
        for (id obj in self) {
            if (!kIndentFirstLine) { [result appendString: prefix]; [result appendString: @"    "]; } /// If the element descriptions doesn't indent the first line, we have to do it here [Oct 2026]
            [result appendString: [obj mf_descriptionWithIndent: indent + 4]];
            [result appendString: @",\n"]; /// We're avoiding `appendFormat:` in case it's slower. Didn't test if worth it. [Oct 2026]
        }
        [result appendString: prefix]; [result appendString: @")"];

        return result;
    }

@end

@implementation NSDictionary (MFDescriptionWithIndent)

    - (NSString *) mf_descriptionWithIndent: (int)indent {

        /// Validate input
        if (indent < 0) indent = 0;

        /// Declare result
        NSMutableString *result = [NSMutableString new];

        /// Indent first line
        NSString *prefix = _stringByRepeatingChar(' ', indent);
        if (kIndentFirstLine) [result appendString: prefix];;

        /// Print empty on one line
        if (!self.count) { [result appendString: @"{}"]; return result; };

        /// Print non-empty collection
        [result appendString: @"{\n"];
        for (id key in self) {
            if (!kIndentFirstLine) { [result appendString: prefix]; [result appendString: @"    "]; }
            [result appendString: [key mf_descriptionWithIndent: indent + 4]];
            [result appendString: @" = "];
            if (kIndentFirstLine) [result appendString: @"\n"];
            [result appendString: [[self objectForKey: key] mf_descriptionWithIndent: indent + 4]];
            [result appendString: @";\n"];
        }
        [result appendString: prefix]; [result appendString: @"}"];

        return result;
    }

@end

#pragma mark - Non Foundation-collection stuff

#import <AppKit/AppKit.h>
#import <objc/runtime.h>

@implementation NSAttributedString (MFDescriptionWithIndent) /// (Could also belong in `NSAttributedString+Additions.m` instead of `MFDescriptionWithIndent.m` ([Dec 2026]))

    - (NSString *) mf_descriptionWithIndent: (int)indent {
        
        /// Validate input
        if (indent < 0) indent = 0;
        
        /// Build result
        NSMutableString *result = [NSMutableString new];
        [self enumerateAttributesInRange: NSMakeRange(0, [self length]) options: 0 usingBlock: ^(NSDictionary<NSAttributedStringKey,id> *attrs, NSRange range, BOOL *stop) {
            [result appendString: [[self string] substringWithRange: range]];
            [result appendString: @"\\"]; /// Append a backslash to signal that the following linebreak isn't part of the string I guess [Dec 2026]
            [result appendFormat: @"\n    %@\n", [attrs mf_descriptionWithIndent: indent + 4]];
        }];
        
        /// Return
        return result;
    }

@end

#if 0 /// Don't really find this more readable. Maybe needs more tweaking [Dec 2026]
    @implementation NSParagraphStyle (MFDescriptionWithIndent)
        
        - (NSString *) mf_descriptionWithIndent: (int)indent {
        
            /// Validate input
            if (indent < 0) indent = 0;
            
            /// Build result
            NSString *result;
            NSMutableDictionary *ivarDict = [NSMutableDictionary new];
            {
                Ivar *ivars;
                
                /// Collect ivars from main `NSParagraphStyle` subobject
                for (Class cls = [self class]; cls != [NSObject class]; cls = class_getSuperclass(cls)) { /// Iterate superclasses in case this is a `NSMutableParagraphStyle`
                    ivars = class_copyIvarList(cls, /*outCount*/NULL);
                    if (ivars) for (int i = 0; ivars[i]; i++) {
                        NSString *key = @(ivar_getName(ivars[i]) ?: "");
                        if ([key isEqual: @"_extraData"]) continue; /// Skip the `_extraData` subobject - we handle it separately below
                        [ivarDict setObject: ([self valueForKey: key] ?: [NSNull null]) forKey: key];
                    }
                    free(ivars);
                }
                
                /// Collect ivars from `_extraData` subobject (Observed [Dec 2026])
                id extraData = [self valueForKey: @"_extraData"];
                if (extraData) {
                    ivars = class_copyIvarList([extraData class], /*outCount*/NULL);
                    if (ivars) for (int i = 0; ivars[i]; i++) {
                        NSString *key = @(ivar_getName(ivars[i]) ?: "");
                        [ivarDict setObject: ([extraData valueForKey: key] ?: [NSNull null]) forKey: key];
                    }
                    free(ivars);
                }
            }
            result = [ivarDict mf_descriptionWithIndent: indent];
            
            /// Return
            return result;
        }

    @end
#endif
