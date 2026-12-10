//
// --------------------------------------------------------------------------
// NSString+Additions.h
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2024
// Licensed under Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import <Foundation/Foundation.h>
#import "DisableSwiftBridging.h"

@interface NSString (Additions)

    + (NSString *_Nonnull) stringRepeatingString: (NSString *_Nonnull)base count: (int)count; /// Too lazy to add `NS_REFINED_FOR_SWIFT` since it's not used from Swift currently [Dec 2026]

    - (MF_SWIFT_UNBRIDGED(NSString                  *)_Nullable) substringMatchingRegex: (MF_SWIFT_UNBRIDGED(NSString *)_Nonnull)regex  NS_REFINED_FOR_SWIFT;
    - (MF_SWIFT_UNBRIDGED(NSMutableAttributedString *)_Nonnull)  attributed                                                             NS_REFINED_FOR_SWIFT;

@end

@interface NSMutableString (Additions)
    
    - (void) capitalizeFirst;
    - (void) trimWhitespace;
    
    - (void) replaceCharactersFromSet:  (MF_SWIFT_UNBRIDGED(NSCharacterSet *)_Nonnull)characterSet withString: (MF_SWIFT_UNBRIDGED(NSString *)_Nonnull)replacement   NS_REFINED_FOR_SWIFT;
    - (void) replaceOccurencesOfString: (MF_SWIFT_UNBRIDGED(NSString *)_Nonnull)searched           withString: (MF_SWIFT_UNBRIDGED(NSString *)_Nonnull)replacement   NS_REFINED_FOR_SWIFT;
    
    - (void) prependString: (MF_SWIFT_UNBRIDGED(NSString *)_Nonnull)indentCharacter    toEachLineWithCount: (int)count NS_REFINED_FOR_SWIFT;
    - (void) prependString: (MF_SWIFT_UNBRIDGED(NSString *)_Nonnull)prependedCharacter count: (int)count               NS_REFINED_FOR_SWIFT;
    
@end
