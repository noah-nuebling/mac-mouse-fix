//
// --------------------------------------------------------------------------
// UIStrings.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2021
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import "UIStrings.h"
#import <Carbon/Carbon.h>
#import "CGSHotKeys.h"
#import "SharedUtility.h"
#import "NSAttributedString+Additions.h"
#import "SFSymbolStrings.h"
#import "Mac_Mouse_Fix-Swift.h"
#import "CoolSFSymbolsFont.h"
#import "Localization.h"

/*
#import "SymbolicHotKeys.h"
*/

@implementation UIStrings

//func flag(country:String) -> String {
//    let base : UInt32 = 127397
//    var s = ""
//    for v in country.unicodeScalars {
//        s.unicodeScalars.append(UnicodeScalar(base + v.value)!)
//    }
//    return String(s)
//}

+ (NSString * _Nullable)flagEmoji:(NSString *)countryCode {
    
    /// Based on: https://stackoverflow.com/a/34995291
    
    /// Check null and validate length
    if (!countryCode || countryCode.length != 2) {
        assert(false && "Expecting two-letter ISO country code");
        return nil;
    }
    
    /// Extract chars
    char16_t chars[2];
    [countryCode getCharacters:chars range:NSMakeRange(0, 2)];
    
    /// Guard: Chars are all uppercase letters
    #define isUpperCaseLetter(char) ('A' <= (char) && (char) <= 'Z')
    if (!isUpperCaseLetter(chars[0]) || !isUpperCaseLetter(chars[1])) {
        assert(false && "Expecting two-letter ISO country code");
        return nil;
    }
    #undef isUpperCaseLetter
    
    /// Transform to pair of regional indicator chars
    char32_t bytes[2] = {
        U'🇦' + (chars[0] - 'A'),
        U'🇦' + (chars[1] - 'A')
    };
    
    /// Get string encoding
    ///     Notes:
    ///     - NSUTF32StringEncoding doesn't work here because it expects a byte-order mark (BOM) at the start, such as 0xFFFE0000
    ///     - All ARM and Intel Apple machines except the old PPC ones are LittleEndian, so we could just hardcode to NSUTF32LittleEndianStringEncoding.
    NSStringEncoding encoding = (CFByteOrderGetCurrent() == CFByteOrderLittleEndian) ? NSUTF32LittleEndianStringEncoding : NSUTF32BigEndianStringEncoding;
    
    /// Make string
    NSString *result = [[NSString alloc] initWithBytes:bytes
                                                length:sizeof(bytes)
                                              encoding:encoding];
    
    /// Return
    return result;
}

/// Other code for obtaining UI strings found in RemapTableController
/// Function for getting extended button string for tooltips found in RemapTableController

+ (NSString *)systemSettingsName {
    if (@available(macOS 13.0, *)) {
        return MFLocalizedString(@"system-settings-name", @"Note: The name of the system settings app in macOS 13 Ventura and later.");
    } else {
        return MFLocalizedString(@"system-settings-name.pre-ventura", @"Note: The name of the system settings app in macOS 12 Monterey and below.");
    }
}

+ (NSString *)getButtonString:(MFMouseButtonNumber)buttonNumber context:(MFButtonStringUsageContext)context {
    
    /// Notes:
    ///     - Having all these different strings for the same buttons, creates extra room for inconsistencies on the side of localizers - so we should do our best with comments and organization of the .xcloc files to help them avoid inconsistencies!
    ///     - Why do we define different button-name strings depending on context?:
    ///         - In some languages the button names have to be inflected differently depending on context.
    ///             -> E.g. if we were using Knopf (masculine) instead of Taste (feminine) in German it would have to be "Mittlerer Knopf" in the group row but "Mittleren Knopf klicken und ziehen" in the trigger string.
    ///         - Also in English we might wanna use title case in some contexts but not in others (although I'm sorta leaning towards using the same capitalization everywhere? Might make it easier to parse visually.)
    
    /// Get map
    ///     According to context.
    
    NSDictionary *map;
    
    if (context == kMFButtonStringUsageContextActionTableTriggerSubstring) {
        
        map = @{
            @1: MFLocalizedString(@"trigger.substring.button-name.primary",     @""),
            @2: MFLocalizedString(@"trigger.substring.button-name.secondary",   @""),
            @3: MFLocalizedString(@"trigger.substring.button-name.middle",      @"."),
            @-1: MFLocalizedString(@"trigger.substring.button-name.numbered",   @""), /// Note to self: Removed the old notes (see later in this line) after giving the trigger.substring. prefix to these string keys, since we're already explaining the capitalization on other `trigger.substring.[...]` comments. || Old notes: All the \"button-name.[...]\" strings should be lowercase unless there's a specific reason to capitalize some words. For example, in Vietnamese, \"Middle Button\" should be localized as \"nút giữa\". Note that not even the first letter is capitalized. That's because the button names will appear in the middle of other pieces of text, and we don't want a randomly capitalized button name in the middle of that text. In English, we capitalize because we're using \"Title Case\", but this isn't common in other languages. So for most languages, these strings should probably be all-lowercase, just like Vietnamese. Exceptions: Some languages have special capitalization rules similar to English \"Title Case\". For example, German always capitalizes all nouns, so therefore \"Middle Button\" should be localized as \"mittlere Taste\" in German. Please see the comment on \"trigger.substring.button-modifier.2\" for more info."), /// Note to self: We put the long comment on the 'numbered'-button-string since that shows up second in the .xcstrings file under alphabetic sorting. We think putting it second has the highest changes of the localizers noticing the comment. Since, if it's first, they might be busy processing "oh here's a new set of strings" /// Old note: || Note: This is capitalized in English since we use 'title case' there. In your language, 'title case' might not be a thing, and you might *not* want to capitalize this. If this string appears at the start of a line, it will be capitalized programmatically.
        };
        
    } else if (context == kMFButtonStringUsageContextActionTableGroupRow) {
        
        map = @{
            @1: MFLocalizedString(@"trigger.y.group-row.button-name.primary",     @""), /// The '.y.' is just used to group things in the .xcstrings file. Not sure if smart.
            @2: MFLocalizedString(@"trigger.y.group-row.button-name.secondary",   @""),
            @3: MFLocalizedString(@"trigger.y.group-row.button-name.middle",      @""
                "Note: The \"trigger.y.group-row.button-name.[...]\" button names are used as headers to group together actions which are triggered by the same button.\n"
                "Note: The \".y\" is there to influence the sorting when you sort by \"Key\" so you hopefully don't have to jump around as much while translating."),
            @-1: MFLocalizedString(@"trigger.y.group-row.button-name.numbered",   @"Note: The comment next to capture-toast.button-name.numbered also applies here."),
        };
        
    } else if (context == kMFButtonStringUsageContextCaptureNotification) {
        
        map = @{
            @1: MFLocalizedString(@"capture-toast.button-name.primary",     @""),
            @2: MFLocalizedString(@"capture-toast.button-name.secondary",   @""),
            @3: MFLocalizedString(
                @"capture-toast.button-name.middle",
                @"Note: These button names will be inserted into other \"capture-toast.buttons.[...]\" strings.\n"
                "\n"
                "Example: \n"
                "Middle Button and Button 4 are now captured by Mac Mouse Fix."
            ),
            @-1: MFLocalizedString(@"capture-toast.button-name.numbered",   @""
                "Note: For visual consistency, capitalization of the these button-name strings should probably follow the capitalization of the trigger.substring.button-name.[...] strings.\n"
                "See trigger.substring.button-modifier.2"),
        };
        
    } else {
        assert(false);
        return nil;
    }

    /// Query map
    NSString *buttonStr = map[@(buttonNumber)];
    if (!buttonStr) {
        NSString *buttonStrFormat = map[@-1];
        buttonStr = stringf(buttonStrFormat, @(buttonNumber));
    }
    
    /// Return
    return buttonStr;
}

+ (NSString *)getButtonStringToolTip:(MFMouseButtonNumber)buttonNumber {
    
    /// Unused:
    ///     28.08.2024: Unused since separating these strings out didn't really make sense for the following reasons:
    ///              - The strings were only used in one place. (For the effect.primary-click, effect.secondary-click, etc. tooltips)
    ///              - We wanted to use these long button names in longer, more descriptive texts, where we'd wanna use them in full sentences like "works like clicking the Primary Mouse Button (also called ...)".
    ///                 But in German that doesn't always work, since we have to put the button names into different grammatical cases depending on context. ("Funktioniert wie das Klicken der Primären Maustaste" (auch genannt ...)")
    ///
    ///              Lesson: Make localized strings as non-modular and non-reused as possible, to give localizers more control over how the English strings are translated in different contexts.
    ///                 This goes against the general intuitions you have as a programmer, but it really makes sense.
    
    assert(false);
    return nil;
    
    #if 0
    
    NSDictionary *buttonNumberToUIString = @{
        @1: xxxMFLocalizedString(@"button-name.tool.primary",   @""),
        @2: xxxMFLocalizedString(@"button-name.tool.secondary", @""),
        @3: xxxMFLocalizedString(@"button-name.tool.middle",    @"Example usage: Open links in a new tab, paste text in the Terminal, and more.\n \nWorks like clicking the Middle Mouse Button (also called the Scroll Wheel Button or Mouse Button 3) on a standard mouse."),
    };
    NSString *buttonStr = buttonNumberToUIString[@(buttonNumber)];
    if (!buttonStr) {
        buttonStr = stringf(xxxMFLocalizedString(@"button-name.tool.numbered", @""), @(buttonNumber));
    }
    return buttonStr;
    
    #endif
}

+ (NSString *)getKeyboardModifierString:(CGEventFlags)flags {
    /// TODO: Maybe make this localizable.
    ///     See macOS keyboard shortcut help article in Korean (uses different convention for showing shortcuts) https://support.apple.com/ko-kr/102650
    NSString *kb = @"";
    CGEventFlags f = flags;
    kb = [NSString stringWithFormat:@"%@%@%@%@",
          (f & kCGEventFlagMaskControl      ? @"⌃" : @"")   ,
          (f & kCGEventFlagMaskAlternate    ? @"⌥" : @"")   ,
          (f & kCGEventFlagMaskShift        ? @"⇧" : @"")   ,
          (f & kCGEventFlagMaskCommand      ? @"⌘" : @"")   ]
//          (f & kCGEventFlagMaskSecondaryFn  ? @"🌐︎": @"")   ] /// Caution: Due to eternalmods, the fn flag doesn't always indicate that the fn/globe key is held. – See EventLoggerForBrad.
            /// Note: [Apr 2025] 🌐︎ is actually a standard unicode symbol! I thought I had to use SFSymbols here – that makes things much easier. || Update: [Jul 2025] On machines without a globe key, `fn ` should perhaps be used. See https://gist.github.com/zmwangx/10571883?permalink_comment_id=5683354#gistcomment-5683354
            /// [Aug 2025] I just found 🎤︎ – another standard unicode for an SFSymbol. 🎤︎ appeared in the `Do you want to enable Dictation?` dialog after I pressed the 🎤︎ key for the first time on a fresh install on Tahoe Beta.
            ///        ... If we find standard unicode symbols for all the macOS keyboard keys, we may not need the `CoolSFSymbolsFont.m` stuff
    ;
    
    return kb;
}
+ (NSString *)getKeyboardModifierStringToolTip:(CGEventFlags)flags {
    
    /// Unused. See `getButtonStringToolTip:`
    
    assert(false);
    
    NSString *kb = @"";
    CGEventFlags f = flags;
    kb = [NSString stringWithFormat:@"%@%@%@%@",
          (f & kCGEventFlagMaskControl ?    [MFLocalizedString(@"modifer-key.tool.control",  @"")   stringByAppendingString:@"-"] : @""),
          (f & kCGEventFlagMaskAlternate ?  [MFLocalizedString(@"modifer-key.tool.option",   @"")    stringByAppendingString:@"-"]  : @""),
          (f & kCGEventFlagMaskShift ?      [MFLocalizedString(@"modifer-key.tool.shift",    @"")     stringByAppendingString:@"-"]   : @""),
          (f & kCGEventFlagMaskCommand ?    [MFLocalizedString(@"modifer-key.tool.command",  @"")   stringByAppendingString:@"-"] : @"")];
    if (kb.length > 0) {
        kb = [kb substringToIndex:kb.length-1]; /// Delete trailing dash
        NSArray *stringArray = [kb componentsSeparatedByString:@"-"];
        kb = [self naturalLanguageListFromStringArray:stringArray];
        kb = [@"Hold " stringByAppendingString:kb];
    }
    
    return kb;
}

+ (NSAttributedString *)getStringForSymbolicHotkey:(CGSSymbolicHotKey)symbolicHotkey flags:(CGEventFlags)flags font:(NSFont *)font {
    return getStringForSystemDefinedEventOrSymbolicHotkey(symbolicHotkey, flags, font);
}

+ (NSAttributedString *)getStringForSystemDefinedEvent:(MFSystemDefinedEventType)systemDefinedEventType flags:(CGEventFlags)flags font:(NSFont *)font {
    return getStringForSystemDefinedEventOrSymbolicHotkey(systemDefinedEventType, flags, font);
}

static NSAttributedString *getStringForSystemDefinedEventOrSymbolicHotkey(int type, CGEventFlags flags, NSFont *fontArg) {
    
    /// Font is used to get SFSymbol fallback images to align correctly
    
    NSString *symbolUnicode = @"􀃬";
    NSString *symbolIdentifier = @"questionmark.square";

    /// Define map
    /// Explanation:
    ///     The values of the map are arrays where `array[0]` is the unicode character of an SF Symbol  and `array[1]` is the identifier of the SF Symbol.
    ///     The unicodeCharacters in the source code below will not display correctly, unless you have a font installed that can render them. The SF Pro font which you can download from Apple's website can render all SF Symbol unicode characters. Mac Mouse Fix ships with the CoolSFSymbols.otf font which can render a subset of SF Symbols that we need for Mac Mouse Fix. We need them for Mac Mouse Fix since unicode is the only way to display SF Symbols in a tooltip, because you can't use an NSAttributedString for a tooltip.
    ///
    ///     All the SF Symbols below should appear as 􀃬 in the source code, unless you have an SF Symbol-supporting font like SF Pro installed - or if you have force quit  Mac Mouse Fix the last time you ran it - which prevents it from unregistering the `CoolSFSymbols.otf` font which it registers as the app launches. If this happens, the `CoolSFSymbols.otf` font will also become unregistered after you you log out.
    ///
    ///     The `CoolSFSymbols.otf` font is registered/unregistered from AppDelegate.m at the time of writing.
    ///
    /// [Oct 2026] Some of these have regular unicode versions like 􀆨 and 􀆡, while some from `getStringForKeyCode:` like `kVK_Tab` should have SF Symbol (because System Font can't render the unicode we're using)
    ///     TODO: Unify the lookup mechanism for all: regular unicode if possible, otherwise SFSymbol in `CoolSFSymbols.otf`.

    NSDictionary *map = @{
        
        /// Symbolic Hotkeys
        @(kMFFunctionKeySHKMissionControl):         @[@"􀇴", @"rectangle.3.group"],
        @(kMFFunctionKeySHKDictation):              @[@"􀊰", @"mic"],
        @(kMFFunctionKeySHKSpotlight):              @[@"􀊫", @"magnifyingglass"],
        @(kMFFunctionKeySHKDoNotDisturb):           @[@"􀆹", @"moon"],
        @(kMFFunctionKeySHKSwitchKeyboard):         @[@"􀆪", @"globe"], /// Note: [Apr 2025] We could use the standard unicode character 🌐︎ instead of the SFSymbol
        @(kMFFunctionKeySHKLaunchpad):              @[@"􀇵", @"square.grid.3x2"],
        
        /// System events
        ///     Note: All the SKHs are over 100 and the system events are under 100, so we can just put them all into one map. If there's a duplicate key in the literal, Xcode will warn us.
        @(NX_KEYTYPE_BRIGHTNESS_DOWN):        @[@"􀆫", @"sun.min"], /// The symbols will all appear as 􀃬 unless you have SF Fonts installed from the Apple Website. But in MMF they will appear properly since we ship a font.
        @(NX_KEYTYPE_BRIGHTNESS_UP):          @[@"􀆭", @"sun.max"],
        @(NX_KEYTYPE_REWIND):                 @[@"􀊉", @"backward"],
        @(NX_KEYTYPE_PLAY):                   @[@"􀊇", @"playpause"],
        @(NX_KEYTYPE_FAST):                   @[@"􀊋", @"forward"],
        @(NX_KEYTYPE_MUTE):                   @[@"􀊠", @"speaker"],
        @(NX_KEYTYPE_SOUND_DOWN):             @[@"􀊤", @"speaker.wave.1"],
        @(NX_KEYTYPE_SOUND_UP):               @[@"􀊨", @"speaker.wave.3"],
        @(NX_KEYTYPE_ILLUMINATION_DOWN):      @[@"􀇭", @"light.min"],
        @(NX_KEYTYPE_ILLUMINATION_UP):        @[@"􀇮", @"light.max"],
        @(NX_POWER_KEY):                      @[@"􀆨", @"power"],
        @(NX_KEYTYPE_CAPS_LOCK):              @[@"􀆡", @"capslock"], /// This symbol doesn't appear on US keyboards, but we disable capturing capslock anyways (doesn't work)

        /// Validation
        /// - We should get an assert fail if we don't comment this out
        /// - Notes:
        ///     - The unicode character should always show up as 􀃬 unless you have SF fonts installed from Apples website.
        ///     - If this unicode character displays as 􀃬 but the ones above display properly, than means that SF Fonts are not registered but `CoolSFSymbols.otf` is.
        ///
        
        //@"someUnsupportedSFSymbol1":                @[@"􁖎", NSNull.null],

        /// [Oct 2026] Additional `NX_` constants from that header that we haven't seen in the wild, yet (and didn't know about until now)
        #if 0
        /* 5*/NX_KEYTYPE_HELP                ///< Probably the help key found on old Apple keyboards, Ins/Insert on Windows keyboards seems to be recogized as the Help key `kVK_Help` but it doesn't do anything.  [Oct 2026]
        /* 8*/NX_UP_ARROW_KEY                ///< Not sure [Oct 2026]
        /* 9*/NX_DOWN_ARROW_KEY              ///< Not sure [Oct 2026]
        /*10*/NX_KEYTYPE_NUM_LOCK            ///< Num Lock on windows keyboards acts as clear under macOS and some modern Apple keyboadrs have this x symbol in the same spot. Should maybe suppor this [Oct 2026]
        /*11*/NX_KEYTYPE_CONTRAST_UP         ///< Not sure [Oct 2026]
        /*12*/NX_KEYTYPE_CONTRAST_DOWN       ///< Not sure [Oct 2026]
        /*13*/NX_KEYTYPE_LAUNCH_PANEL        ///< Not sure [Oct 2026]
        /*14*/NX_KEYTYPE_EJECT               ///< Probably the top right eject key when Macs still had optical disk drives - should maybe suppor this [Oct 2026]
        /*15*/NX_KEYTYPE_VIDMIRROR           ///< Opus 5.5 says maybe display mirroring key found on first MacBook Pro. The icon looks like `rectangle.on.rectangle` [Oct 2026]
        /*17*/NX_KEYTYPE_NEXT                ///< Not sure [Oct 2026]
        /*18*/NX_KEYTYPE_PREVIOUS            ///< Not sure [Oct 2026]
        /*23*/NX_KEYTYPE_ILLUMINATION_TOGGLE ///< Can't find any SFSymbol for this. Appears on original MBP I think - Icon looks like `light.min` but without the dots. (so just a dash) [Oct 2026]
        /*25*/NX_KEYTYPE_MENU                ///< Not sure. Ideas: The context menu key that current full-size Apple keyboards have instead of the insert key. Opus 5.5 thinks it's the MENU key on Apple TV remote. Weird. [Oct 2026]
        #endif
    };

    NSArray *rmap = map[@(type)];
    if (rmap && rmap != [NSNull null]) {
        symbolUnicode = rmap[0];
        symbolIdentifier = rmap[1];
    }

    /// Validate
    if (runningDebugMode())
    for (NSNumber *typeNS in map) if (map[typeNS] != [NSNull null]) {
        NSString *fallbackUnicode = map[typeNS][0];
        BOOL fallbackCharIsSupported = [CoolSFSymbolsFont symbolCharacterIsDisplayable: fallbackUnicode];
        mfassert(fallbackCharIsSupported, @"Error: Fallback character %@ for SFSymbol %@ is not supported by our CoolSFSymbols font. It will not display correctly unless the user has a font installed that can display SF Symbols. To fix this, generate a new font using the createsfsymbols.py script and replace the CoolSFSymbols.otf font included in the Mac Mouse Fix bundle", fallbackUnicode, map[typeNS][1]);
    }
    
    /// Validate
    mfassert(![symbolIdentifier isEqual: @"questionmark.square"], @"No visualization programmed for system event with type: %d, flags: %llu", type, flags);

    NSAttributedString *keyStr;
    if ((NO)) {
        /// TEST - always use the SF Symbol unicode directly
        keyStr = symbolUnicode.attributed;
    } else {
        /// Get symbol image and attach it to keyStr
        keyStr = [SFSymbolStrings keyStringWithSymbol:symbolIdentifier fallbackString:symbolUnicode font:fontArg];
    }
    
    /// Combine with flagsString and return
    NSString *flagsStr = [UIStrings getKeyboardModifierString:flags];
    return symbolStringWithModifierPrefix(flagsStr, keyStr);
}

+ (NSString *) getStringForKeyCode: (CGKeyCode)vk {
    /// [Sep 2026] Adapted for Mac Mouse Fix from MASShortcut.m > keyCodeString
    ///     Small: Maybe rename methods in this file to standard Apple pattern so this is called `stringForVirtualKeyCode:`

    // Some key codes don't have an equivalent
    switch (vk) {
        case kVK_F1: return @"F1";
        case kVK_F2: return @"F2";
        case kVK_F3: return @"F3";
        case kVK_F4: return @"F4";
        case kVK_F5: return @"F5";
        case kVK_F6: return @"F6";
        case kVK_F7: return @"F7";
        case kVK_F8: return @"F8";
        case kVK_F9: return @"F9";
        case kVK_F10: return @"F10";
        case kVK_F11: return @"F11";
        case kVK_F12: return @"F12";
        case kVK_F13: return @"F13";
        case kVK_F14: return @"F14";
        case kVK_F15: return @"F15";
        case kVK_F16: return @"F16";
        case kVK_F17: return @"F17";
        case kVK_F18: return @"F18";
        case kVK_F19: return @"F19";
        case kVK_F20: return @"F20";

        case kVK_Space:         return @" Space";
        case kVK_Escape:        return /*@" Esc"*/@"⎋"; /// [Sep 2026] ⎋ is what AppKit uses in MenuBar, so it's familiar.
        case kVK_Delete:        return @"⌫";
        case kVK_ForwardDelete: return @"⌦";
        case kVK_LeftArrow:     return @"◀";
        case kVK_RightArrow:    return @"▶";
        case kVK_UpArrow:       return @"▲";
        case kVK_DownArrow:     return @"▼";
        case kVK_Help:          return @"?⃝";
        case kVK_PageUp:        return @"↑";
        case kVK_PageDown:      return @"↓";
        case kVK_End:           return @"⤓";
        case kVK_Home:          return @"⤒";
        case kVK_Tab:           return @"⇥"; /// [Sep 2026] This renders with Lucida Grande (instead of System font), says Claude.
        case kVK_Return:        return @"⏎"; //@"↩";

        // Keypad
        case kVK_ANSI_Keypad0: return @"0";
        case kVK_ANSI_Keypad1: return @"1";
        case kVK_ANSI_Keypad2: return @"2";
        case kVK_ANSI_Keypad3: return @"3";
        case kVK_ANSI_Keypad4: return @"4";
        case kVK_ANSI_Keypad5: return @"5";
        case kVK_ANSI_Keypad6: return @"6";
        case kVK_ANSI_Keypad7: return @"7";
        case kVK_ANSI_Keypad8: return @"8";
        case kVK_ANSI_Keypad9: return @"9";
        case kVK_ANSI_KeypadDecimal:  return @".";
        case kVK_ANSI_KeypadMultiply: return @"*";
        case kVK_ANSI_KeypadPlus:     return @"+";
        case kVK_ANSI_KeypadClear:    return @"⌧";
        case kVK_ANSI_KeypadDivide:   return @"/";
        case kVK_ANSI_KeypadEnter:    return @"⌅";
        case kVK_ANSI_KeypadMinus:    return @"-";
        case kVK_ANSI_KeypadEquals:   return @"=";

    }
    
    // Everything else should be printable so look it up in the current ASCII capable keyboard layout
    OSStatus error = noErr;
    NSString *keystroke = nil;
    TISInputSourceRef inputSource = TISCopyCurrentASCIICapableKeyboardLayoutInputSource();
    if (inputSource) {
        CFDataRef layoutDataRef = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData);
        if (layoutDataRef) {
            UCKeyboardLayout *layoutData = (UCKeyboardLayout *)CFDataGetBytePtr(layoutDataRef);
            UniCharCount length = 0;
            UniChar  chars[256] = { 0 };
            UInt32 deadKeyState = 0;
            error = UCKeyTranslate(layoutData, (UInt16)vk, kUCKeyActionDisplay, 0, // No modifiers
                                   LMGetKbdType(), kUCKeyTranslateNoDeadKeysMask, &deadKeyState,
                                   sizeof(chars) / sizeof(UniChar), &length, chars);
            keystroke = ((error == noErr) && length ? [NSString stringWithCharacters:chars length:length] : @"");
        }
        CFRelease(inputSource);
    }
    
    // Validate keystroke
    //if (runningDebugMode()) /// Opus says this might be necessary to protect us from UCKeyTranslate outputting unprintable characters, though I can't see any problem. [Sep 2026]
    if (keystroke.length) {
        static NSMutableCharacterSet *validChars = nil;
        if (validChars == nil) {
            validChars = [[NSMutableCharacterSet alloc] init];
            [validChars formUnionWithCharacterSet:[NSCharacterSet alphanumericCharacterSet]];
            [validChars formUnionWithCharacterSet:[NSCharacterSet punctuationCharacterSet]];
            [validChars formUnionWithCharacterSet:[NSCharacterSet symbolCharacterSet]];
        }
        for (NSUInteger i = 0, length = keystroke.length; i < length; i++) {
            if (![validChars characterIsMember:[keystroke characterAtIndex:i]]) {
                keystroke = @"";
                break;
            }
        }
    }
    
    // Finally, we've got a shortcut!
    return keystroke.uppercaseString;
}

+ (NSAttributedString *)getStringForKeyCode:(CGKeyCode)keyCode flags:(CGEventFlags)flags font:(NSFont *)font {
    
    /// Note:
    /// - `font` is passed in to get image attachments to align correctly
    
    /// Declare statics
    static NSMutableDictionary *_hotKeyCache;
    static CGSSymbolicHotKey _highestSymbolicHotKeyInCache = 0;
    
    /// Get modifer flags str
    NSString *flagsStr = [UIStrings getKeyboardModifierString:flags];
    
    /// Get keyboard key string from MASShortcut
    NSString *keyStr = [UIStrings getStringForKeyCode: keyCode];

    if (![keyStr isEqual:@""]) {
        
        NSString *combinedString = stringf(@"%@%@", flagsStr, keyStr);
        combinedString = stringByTrimmingLeadingWhiteSpace(combinedString);
        /// ^ Some keyStrings have leading whitespace (name " Space") to look better with preceding modifiers. But if there are no modifiers the leading space looks weird.
        
        return combinedString.attributed;
        
    } else {
        
        /// Fallback for special apple-keyboard keys which don't have corresponding unicode characters
        ///     E.g. the dictationKey, missionControlKey, etc.
        
        /// Create cache
        static dispatch_once_t onceToken;  dispatch_once(&onceToken, ^{
            _hotKeyCache = [NSMutableDictionary dictionary];
        });
        
        /// Get shk
        NSNumber *symbolicHotkey;
        
        /// Try to retrieve from cache
        ///     Note: [Apr 2025] We could use `CGSGetSymbolicHotKeyValue()` to confirm that the `_hotKeyCache` value is not out-of-date. But I guess that would happen in very rare edge-cases.
        symbolicHotkey = _hotKeyCache[@[@(keyCode), @(flags)]];
        
        /// If not found in cache - search new value
        if (symbolicHotkey == nil) {
            
            /// Search symbolic hotkeys.
            CGSSymbolicHotKey shk = _highestSymbolicHotKeyInCache;
            while (shk < 512) { /// 512 is arbitrary
                
                /// TODO: Define/Set `shk < 512` to a well-considered constant based on our experiments inside EventLoggerForBrad
                
                /// Get info about the SHK
                unichar keyEquivalent;
                CGKeyCode virtualKeyCode;
                CGSModifierFlags modifiers;
                CGSGetSymbolicHotKeyValue(shk, &keyEquivalent, &virtualKeyCode, &modifiers);
                if (virtualKeyCode == 126) {
                    /// Why did we put this if-statement??
                }
                
                /// Store in cache for later
                _hotKeyCache[@[@(virtualKeyCode), @(modifiers)]] = @(shk);
                
                /// Check if shk is what we're looking for.
                ///     TODO: Check if this shk's `modifiers` actually fit the `flags` arg (?)
                if (((CGKeyCode)virtualKeyCode) == keyCode) {
                    symbolicHotkey = @(shk);
                    break;
                }
                
                shk++;
            }
        }
        
        /// If symbolicHotKey found for keyCode and flags -> generate keyStr based on symbolicHotKey
        
        NSAttributedString *result = nil;
        
        if (symbolicHotkey != nil) {
            CGSSymbolicHotKey shk = (CGSSymbolicHotKey)symbolicHotkey.integerValue;
            result = [self getStringForSymbolicHotkey:shk flags:flags font:font];
        } else {
            assert(false);
        }
        
        return result;
    }
}

static NSMutableAttributedString *symbolStringWithModifierPrefix(NSString *modifierStr, NSAttributedString *symbolStr) {
    
    if (modifierStr == nil) {
        modifierStr = @"";
    }
    if (symbolStr == nil) {
        symbolStr = [[NSAttributedString alloc] initWithString:@""];
    }
    
    NSMutableAttributedString *result = [[NSMutableAttributedString alloc] initWithString:modifierStr];
    [result appendAttributedString:symbolStr];
    
    return result;
}


/// vvv Moved this stuff to SFSymbolStrings.swift TODO: Remove

//static NSAttributedString *stringWithSymbol(NSString *symbolName, NSString *fallbackString, NSFont *font) {
//
//    /// Image
//    /// Try to get SFSymbol first, fall back to bundled image
//    /// Why aren't we using [NSAttributedString stringWithSymbol:hPadding:vOffset:fallback:] anymore?
//
//    NSImage *sfSymbol = nil;
//    if (@available(macOS 11.0, *)) {
//        sfSymbol = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:@""];
//    }
//    BOOL useBundledImage = sfSymbol == nil; // arc4random_uniform(2) == 0; // YES; //sfSymbol == nil;
//
//    NSImage *symbol = nil;
//    if (useBundledImage) { /// Fallback to bundled image
//        symbol = [NSImage imageNamed:symbolName];
//    } else {
//        symbol = sfSymbol;
//    }
//
//    /// Early return
//    ///     If no symbol is found anywhere, just return the fallback string.
//    if (symbol == nil) {
//        return [[NSAttributedString alloc] initWithString:fallbackString];
//    }
//
//    /// Fix fallback tint
//    if (useBundledImage) {
//        symbol = [symbol coolTintedImage:symbol color:NSColor.textColor];
//    }
//
//    /// Store fallback
//    ///     This is read in `[NSAttributedString coolString]`. Maybe elsewhere
//    ///     Storing in `accessibilityDescription` is kind of hacky
//    symbol.accessibilityDescription = fallbackString;
//
//    /// Image ->  textAattachment
//    NSTextAttachment *symbolAttachment = [[NSTextAttachment alloc] init];
//    symbolAttachment.image = symbol;
//
//    /// Fix fallback alignment
//
//    if (useBundledImage) {
//
//        /// Fix alignmentRect centering
//        ///     - I don't think this makes any sense
//        ///     - The alignmentRect seems to be ignored when rendering non-SFSymbol images (Maybe it's also ignored for SFSymbol images - haven't tested much)
//        ///     - So we try to offset the image such that the alignment rect center is preserved. I don't think this makes sense since when we render non-sfsymbol images they don't even have an alignmentRect since they are just loaded from pure images. Also the SFSymbols alignment rects ARE always centered in the image from what I've seen
//        ///     -> TODO: Remove
//
//        double alignmentOffsetX = 0.0;
//        double alignmentOffsetY = 0.0;
//
//        if (useBundledImage) {
//
//            double centerX1 = symbol.alignmentRect.origin.x + symbol.alignmentRect.size.width/2.0;
//            double centerY1 = symbol.alignmentRect.origin.y + symbol.alignmentRect.size.height/2.0;
//
//            double centerX2 = symbol.size.width/2.0;
//            double centerY2 = symbol.size.height/2.0;
//
//            alignmentOffsetX = centerX2 - centerX1;
//            alignmentOffsetY = centerY2 - centerY1;
//        }
//
//        /// Fix font alignment
//        [UIStrings centerImageAttachment:symbolAttachment image:symbol font:font offsetX:alignmentOffsetX offsetY: alignmentOffsetY];
//    }
//
//    /// Create textAttachment -> String
//    NSAttributedString *string = [NSAttributedString attributedStringWithAttachment:symbolAttachment];
//
//    /// Check darmode
//    BOOL isDarkmode = NO;
//    if (@available(macOS 10.14, *)) if (NSApp.effectiveAppearance.name == NSAppearanceNameDarkAqua) isDarkmode = YES;
//
//
//    /// Polish weight, size, alighment
//    /// Not sure why this stuff also works for the fallback but it does
//    /// This is probably very specific to displaying in the keyCaptureView. Might want to refactor and put core functionality into `NSAttributedString+Additions`
//
//    if (isDarkmode) {
//        string = [string attributedStringByAddingWeight:0.4];
//        string = [string attributedStringByAddingBaseLineOffset:0.39];
//    } else {
//        string = [string attributedStringByAddingWeight:0.3];
//        string = [string attributedStringByAddingBaseLineOffset:0.39];
//    }
//
//    string = [string attributedStringBySettingFontSize:11.4];
//
//    /// Return
//    return string;
//}

+ (NSMutableString *) naturalLanguageListFromStringArray: (NSArray<NSString *> *)stringArray {
    
    /// See:
    /// - https://developer.apple.com/forums/thread/91225
    /// - Locale.current.groupingSeparator (Actually we should use `MFLocale()` if anything, not `Locale.current` – see `MFLocale()` [Feb 2026])
    
    NSMutableArray<NSString *> *sa = [stringArray mutableCopy];
    
    NSMutableString *outString;
    
    if (sa.count == 0) {
        
        outString = [NSMutableString new];
        
    } else if (sa.count == 1) {
        
        outString = [[sa firstObject] mutableCopy];
        
    } else if (sa.count > 1) {
        
        NSString *lastString = [sa lastObject];
        [sa removeLastObject];
        
        NSArray *firstStrings = sa;
        
        NSString *join = MFLocalizedString(@"join-list", @""
            "Note: This string joins elements in a list except the second-to-last and last one.\n"
            "Note: The English string contains a space after the comma."
        );
        NSString *joinLast = MFLocalizedString(@"join-list.last", @""
            "Note: This format string joins the second-to-last element and the last element in a list of items\n"
            "Note: \"%1$@\" will be replaced by the second-to-last element, and \"%2$@\" will be replaced by the last element."
        );
        
        outString = stringf(joinLast, [firstStrings componentsJoinedByString:join], lastString);
    } else {
        assert(false);
    }
    
    /// On trimming whitespace: Not sure if trimming whitespace here is a good idea. If we always trim whitespace right before a string is displayed to the user this should be unnecessary.
    [outString trimWhitespace];
    
    return outString;
}

/// Helper

NSString *stringByTrimmingLeadingWhiteSpace(NSString *str) {

    NSRange range = [str rangeOfString:@"^\\s*" options:NSRegularExpressionSearch];
    return [str stringByReplacingCharactersInRange:range withString:@""];
}

@end
