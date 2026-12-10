//
// --------------------------------------------------------------------------
// NSAttributedString+Additions.h
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2021
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import <Foundation/Foundation.h>
#import <Cocoa/Cocoa.h>
#import "MarkdownParser/MarkdownParser.h"

NS_ASSUME_NONNULL_BEGIN

@interface NSFont (MFIntentionalFontAttributes) /// Helper/hack thing (causing bugs and I don't fully understand anymore) [Dec 2026]
    - (NSMutableDictionary<NSFontDescriptorAttributeName, id> *)mf_intentionalFontAttributesWithFallbackToCurrent: (bool)fallbackToCurrent;
@end

@interface NSAttributedString (Additions)

    /// Measure size
    - (NSSize) sizeAtMaxWidth: (CGFloat)maxWidth;
    
    /// Attachments fallback
    - (NSString *) stringWithAttachmentDescriptions;
    
    /// Character manipulations
    - (NSMutableArray<NSAttributedString *> *) split: (NSString *)separator maxSplit: (int)maxSplit;
    
    /// Format
    + (instancetype _Nonnull) attributedStringWithAttributedFormat: (NSAttributedString *_Nonnull)format args: (NSAttributedString *_Nullable __strong [_Nonnull])args argcount: (int)argcount;
    
    /// Debug
    + (NSDictionary *) mf_unwrappedAttributes: (NSDictionary *)attributes;

@end

/// `MFAttributedStringPath` constants.
///     These are keys for all the attributedString attributes we're manipulating currently [Dec 2026]. (Some of these are only used in one place, but I guess it's nice to have them all centralized)
///     These are functions instead of macros/constants so they are compatible with Swift [Dec 2026]
typedef NSArray MFAttributedStringPath;

    static inline MFAttributedStringPath *kMFAttributedStringPath_Color(void)              { return @[NSForegroundColorAttributeName]; }                                  ///< Pass an `NSColor`
    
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
    - (void) fillOutBaseAttributes: (NSDictionary<NSAttributedStringKey, id> *)baseAttributes; /// Referred to as `asBase` [Dec 2026]
    void assignAttributedStringKeepingBase(NSAttributedString *_Nonnull *_Nonnull assignee, NSAttributedString *newValue);
@end

NS_ASSUME_NONNULL_END
