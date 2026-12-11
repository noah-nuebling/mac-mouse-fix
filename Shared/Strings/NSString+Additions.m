//
// --------------------------------------------------------------------------
// NSString+Additions.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2024
// Licensed under Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import "NSString+Additions.h"
#import "NSAttributedString+Additions.h"
#import "NSString+Steganography.h"

@implementation NSString (Additions)

    + (NSString *) stringRepeatingString: (NSString *)base count: (int)count {
        return [@"" stringByPaddingToLength: [base length]*count withString: base startingAtIndex: 0];
    }

    - (NSString *) substringMatchingRegex: (NSString *)regex {
        NSRange range = [self rangeOfString: regex options: NSRegularExpressionSearch];
        return range.location != NSNotFound ? [self substringWithRange: range] : nil;
    }

    - (NSMutableAttributedString *) attributed {
        return [[NSMutableAttributedString alloc] initWithString: self];
    }

@end

@implementation NSMutableString (Additions)
    
    #pragma mark - Replace
    
    - (void) replaceCharactersFromSet: (NSCharacterSet *)characterSet withString: (NSString *)replacement {
        NSRange searchRange = NSMakeRange(0, [self length]);
        while (1) {
            NSRange range = [self rangeOfCharacterFromSet: characterSet options: 0 range: searchRange];
            if (range.location == NSNotFound) break;
            [self replaceCharactersInRange: range withString: replacement];
            NSUInteger newSearchRangeStart = range.location + [replacement length];
            searchRange = NSMakeRange(newSearchRangeStart, [self length] - newSearchRangeStart);
            
        }
    }
    - (void) replaceOccurencesOfString: (NSString *)searched withString: (NSString *)replacement {
        [self replaceOccurrencesOfString: searched withString: replacement options: 0 range: NSMakeRange(0, [self length])];
    }

    #pragma mark Trim whitespace
    
    - (void) capitalizeFirst {
        
        /// Notes:
        ///     We could probably just use `-[NSAttributedString localizedCapitalizedString]` or something but we need to skipp over the zero-width characters we insert when taking screenshots (See `NSString+Steganography.m` and `-MF_ANNOTATE_LOCALIZED_STRINGS`) [Sep 2025]
        
        if (![self length]) return;
        
        /// Find the first non-invisible letter
        ///     Note: We used to use `NSCharacterSet.letterCharacterSet` but that skips over numbers (which we don't want for Turkish '5. Button' strings) (This is ported from the claude-translation branch, the current master branch doesn't actually have any such strings says Opus 5.5) [Dec 2026]
        NSMutableCharacterSet *skippedCharacters = [NSMutableCharacterSet new];
        [skippedCharacters formUnionWithCharacterSet: [NSString secretMessageChars]];                       /// Skip secretMessage [Dec 2026]
        [skippedCharacters formUnionWithCharacterSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];   /// We skip whitespace as well because one of our callsites adds spaces before (instead of after) calling this and I guess it's 'safer' [Dec 2026] | Do we still even need `[NSString secretMessageChars]` or is it a subset? [Dec 2026]
        
        NSRange firstNonSecretCharRange = [self rangeOfCharacterFromSet: [skippedCharacters invertedSet]];
        if (firstNonSecretCharRange.location == NSNotFound) return;
        
        [self replaceCharactersInRange: firstNonSecretCharRange withString: [[self substringWithRange: firstNonSecretCharRange] localizedUppercaseString]];
    }
    
    
    - (void) trimWhitespace {
        
        /// Deletes leading, trailing, and duplicate whitespace from a string.
        ///     Also removes leading and trailling newlines (but not duplicate newlines)
        ///     "Trimming" should maybe be "stripping"? Trimming usually only refers to cutting off the leading and trailing.
        ///
        ///     Performance:
        ///     - I was somehow worrying about the performance of this but I used an MFBenchmark and it takes 0.003 ms on averate (3/1000 of a millisecond), so nothing to worry about.
        ///
        ///     Usage:
        ///         This is widely used to 'normalize' translator strings and programmatically-assembled strings before displaying in UI [Dec 2026]
        
        /// Null check
        if (![self length]) return;
        
        /// Create mutable result
        NSMutableString *s = self;
        
        /// Create shorthands
        NSCharacterSet *whitespaceChars = NSCharacterSet.whitespaceCharacterSet;
        NSCharacterSet *whitespaceAndNewlineChars = NSCharacterSet.whitespaceAndNewlineCharacterSet;
        
        /// Skip over secretMessage
        ///     Skip over the zero-width characters we insert when taking screenshots (See `NSString+Steganography.m`) [Sep 2025]
        NSInteger realStartIndex = 0;
        if ([[[NSProcessInfo processInfo] arguments] containsObject: @"-MF_ANNOTATE_LOCALIZED_STRINGS"]) {
            for (int i = 0; i < [s length]; i++) {
                BOOL isSecretMessageChar = [[NSString secretMessageChars] characterIsMember: [self characterAtIndex: i]]; /// [Sep 2025] Maybe we should use `-[NSString _secretMessages]` instead?
                if (!isSecretMessageChar) {
                    realStartIndex = (NSInteger)i;
                    break;
                }
            }
        }
        
        {
            /// Remove leading whitespace
            bool foundLeadingNonWhitespace = 0;
            for (int i = realStartIndex; i < [s length]; i++) {
                if (![whitespaceAndNewlineChars characterIsMember: [self characterAtIndex: i]]) {
                    [s deleteCharactersInRange: NSMakeRange(realStartIndex, i - realStartIndex)]; /// (i-1) is the last of the leading whitespace chars
                    foundLeadingNonWhitespace = 1; break;
                }
            }
            if (!foundLeadingNonWhitespace) [s deleteCharactersInRange: NSMakeRange(realStartIndex, s.length - realStartIndex)]; /// Edge case: Reached the end of the string and it's all whitespace – delete it all.
                
            /// Remove trailling whitespace
            for (int i = (int)[s length]-1; i >= realStartIndex; i--)
            if (![whitespaceAndNewlineChars characterIsMember: [self characterAtIndex: i]]) {
                [s deleteCharactersInRange: NSMakeRange(i+1, s.length - (i+1))]; /// (i+1) is the first of the trailing whitespace chars
                break;
            }
            
            /// Remove duplicates
            ///     Note how we're using `whitespaceChars` here not `whitespaceAndNewlineChars`. Since we don't want to remove double linebreaks.
            for (int i = realStartIndex; i < (int)[s length]-1; i++) /// Only iterate up to the second-last element. [Sep 2025]
            if ([whitespaceChars characterIsMember: [self characterAtIndex: i]] &&
                [whitespaceChars characterIsMember: [self characterAtIndex: i+1]])
            {
                [s deleteCharactersInRange: NSMakeRange(i, 1)]; /// Found duplicate whitespace - delete the first one, and don't increment i
                i--;
            }
        }
    }

    #pragma mark - Prepend/prefix/indent
    
    - (void) prependString: (NSString *)prefix toEachLineWithCount: (int)count {
    
        /// Indents a string by prepending a prefix to each line [Dec 2026]
        /// Note: [Apr 2025]
        ///     - Could also implement this with regex find-and-replace.
        ///     - We have multiple implementations of 'addIndent' functions. Search for `)(.)` to find the ones using regex find-and-replace
        ///     - At some point we should probably consolidate the implementations
        
        NSString *repeatedPrefix = [NSString stringRepeatingString: prefix count: count];
        NSRange searchRange = NSMakeRange(0, [self length]);
        NSRange linebreakRange = NSMakeRange(0, 0);
        
        while (1) {
            [self insertString: repeatedPrefix atIndex: NSMaxRange(linebreakRange)]; /// The loop starts by inserting so the first line also gets the prefix. (Which often isn't actually desirable, but this is barely used [Dec 2026])
            
            NSUInteger newSearchRangeStart = NSMaxRange(linebreakRange)+[repeatedPrefix length];
            searchRange = NSMakeRange(newSearchRangeStart, [self length]-newSearchRangeStart);
            
            linebreakRange = [self rangeOfCharacterFromSet: [NSCharacterSet newlineCharacterSet] options: 0 range: searchRange];
            if (linebreakRange.location == NSNotFound) break;
        }
    }

    - (void) prependString: (NSString *)prefix count: (int)count {
        /// If we didn't base all our string manipulation around NSMutableStrings we could use `stringByPaddingToLength:withString:startingAtIndex:` directly for this. [Dec 2026]
        [self insertString: [NSString stringRepeatingString: prefix count: count] atIndex: 0];
    }
    
@end
