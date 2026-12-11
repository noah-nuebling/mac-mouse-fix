//
// --------------------------------------------------------------------------
// NSAttributedString+Additions.h
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2021
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

///
/// How to modify attributedString characters? [Dec 2026]
///     Use `-[NSMutableAttributedString mutableString]` proxy
///
/// How to modify attributedString attributes? [Dec 2026]
///     (Explaining the `fillOutBase`, `intentionalAttributes` and `MFAttributedStringPath` concepts [Dec 2026])
///     Use `setValue:forAttributePath:` to explicitly/'intentionally' set specific attributes and `fillOutBaseAttributes:` to set 'base' attributes without overriding any of the 'explicitly' set ones. [Dec 2026]
///     Why so complicated? [Dec 2026]
///         We sometimes need different parts of the code setting different attributes of a string.
///             For example the MarkdownParser might want to define a substring as bold or make it a link, or the toast generating code might attach an image or want to define the textSize.
///             But then later code will want to define the 'default' or 'base' font/size/color depending on what context the text ends up appearing in (as a primary or secondary label or whatever).
///         Problem is some of these attributes like 'bold' or 'alignment' aren't directly contained as attribute dict entries, but are nested inside objects (`NSFont`/`NSParagraphStyle`) which makes it pretty weird
///             to set these attributes alone, because you have to create the whole object with more attributes than you wanted to set, and the conversion between the attributes and the object can also be lossy and weird I think (NSFont))
///         So we built some extra infrastructure that lets us set any of the 'nested' attributes in a uniform way (See `MFAttributedStringPath`) while also keeping track of which attributes were set explicitly
///             vs which ones just got created as a byproduct of creating a default object. (See `intentionalAttributes`)
///             And all those 'non-intentional' ones  then get overridden when we apply `fillOutBaseAttributes:`.
///         Alternatives:
///             - Maybe if we could change the client code to always apply the 'base' attributes first, we wouldn't need any of this. [Dec 2026]
///             - You could only build a dict of the `intentionalAttributes` and then convert to real NSAttributedString attributes at the end - might be more efficient (simpler?) but might require some usage-site refactors(?)
///             - I don't really understand why we have this split between the 'explicit' attributes and the 'base' attributes. Maybe there's a simplification / unification of the concepts/API possible? [Dec 2026]
///
///     History:
///         [Dec 2026]
///         Implementation used to be much more complicated and boilerplate-y and hard-to-debug before [Dec 11 2026], but we also deleted a bunch of old code, some might have still been interesting.
///



#import <Foundation/Foundation.h>
#import <Cocoa/Cocoa.h>
#import "MarkdownParser/MarkdownParser.h"

NS_ASSUME_NONNULL_BEGIN

@interface NSAttributedString (Additions)

    /// Measure size
    - (NSSize) sizeAtMaxWidth: (CGFloat)maxWidth;
    
    /// Attachments fallback
    - (NSString *) stringWithAttachmentDescriptions;
    
    /// Character manipulations
    - (NSMutableArray<NSAttributedString *> *) split: (NSString *)separator maxSplit: (int)maxSplit;
    
    /// Format
    + (instancetype _Nonnull) attributedStringWithAttributedFormat: (NSAttributedString *_Nonnull)format args: (NSAttributedString *_Nullable __strong [_Nonnull])args argcount: (int)argcount;

@end

/// `MFAttributedStringPath` constants.
///     These are keys for all the attributedString attributes we're manipulating currently [Dec 2026]. (Some of these are only used in one place, but I guess it's nice to have them all centralized)
///     These are functions instead of macros/constants so they are compatible with Swift [Dec 2026]
typedef NSArray MFAttributedStringPath;

    static inline MFAttributedStringPath *kMFAttributedStringPath_Color(void)              { return @[NSForegroundColorAttributeName]; }                                   ///< Pass an `NSColor`
    
    static inline MFAttributedStringPath *kMFAttributedStringPath_FontWeight(void)         { return @[NSFontAttributeName, NSFontTraitsAttribute, NSFontWeightTrait]; }    ///< Pass values like `NSFontWeightBold`
    static inline MFAttributedStringPath *kMFAttributedStringPath_FontSize(void)           { return @[NSFontAttributeName, NSFontSizeAttribute]; }                         ///< Pass values like `[NSFont systemFontSize]`
    
    static inline MFAttributedStringPath *kMFAttributedStringPath_ParagraphSpacing(void)   { return @[NSParagraphStyleAttributeName, @"paragraphSpacing"]; }               ///< See `NSParagraphStyle.paragraphSpacing`
    static inline MFAttributedStringPath *kMFAttributedStringPath_LineBreakStrategy(void)  { return @[NSParagraphStyleAttributeName, @"lineBreakStrategy"]; }              ///< See `NSParagraphStyle.lineBreakStrategy`. `NSLineBreakStrategyPushOut` disables orphaned words I think [Dec 2026]
    static inline MFAttributedStringPath *kMFAttributedStringPath_Alignment(void)          { return @[NSParagraphStyleAttributeName, @"alignment"]; }                      ///< See `NSParagraphStyle.alignment`. Pass`NSTextAlignment` value.
    
    static inline MFAttributedStringPath *kMFAttributedStringPath_LinkURL(void)            { return @[NSLinkAttributeName]; }
    static inline MFAttributedStringPath *kMFAttributedStringPath_Underline(void)          { return @[NSUnderlineStyleAttributeName]; }                                     
    static inline MFAttributedStringPath *kMFAttributedStringPath_BaselineOffset(void)     { return @[NSBaselineOffsetAttributeName]; }

@interface NSMutableAttributedString (Additions)
    
    /// Attribute manipulation
    /// For usage guide, see Apple Typography Human Interface Guidelines: https://developer.apple.com/design/human-interface-guidelines/typography
    - (void) setValue: (id)attributeValue forAttributePath: (MFAttributedStringPath *)keypath;
    - (void) setValue: (id)attributeValue forAttributePath: (MFAttributedStringPath *)keypath substring: (NSString *)substring;
    - (void) setValue: (id)attributeValue forAttributePath: (MFAttributedStringPath *)keypath range: (NSRange)range;
    
@end

/// `asBase` mechanism
@interface NSAttributedString (asBase)
    + (NSDictionary<NSAttributedStringKey, id> *) defaultAttributes;
    + (NSDictionary<NSAttributedStringKey, id> *) hintAttributes;   
@end
@interface NSMutableAttributedString (asBase)
    - (void) fillOutBaseAttributes: (NSDictionary<NSAttributedStringKey, id> *)baseAttributes; /// Referred to as `asBase` in some comments and stuff due to historical method name [Dec 2026]
    void assignAttributedStringKeepingBase(NSAttributedString *_Nonnull *_Nonnull assignee, NSAttributedString *newValue);
@end

NS_ASSUME_NONNULL_END
