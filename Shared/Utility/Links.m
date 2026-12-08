//
// --------------------------------------------------------------------------
// Links.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2024
// Licensed under Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import "Links.h"
#import "SharedUtility.h"
#import "Logging.h"

#define range(i, n) (int i = 0; i < (n); i++)

MFLinkID _knownMFLinkIDs[] = { /// For validation, see header [Dec 2026]
    kMFLinkID_MMFLActivate,
    kMFLinkID_BuyMeAMilkshake,
    kMFLinkID_MacOSSettingsLoginItems,
    kMFLinkID_MacOSSettingsPrivacyAndSecurity,
    kMFLinkID_MailToNoah,
    kMFLinkID_Website,
    kMFLinkID_GitHub,
    kMFLinkID_Acknowledgements,
    kMFLinkID_HelpTranslate,
    kMFLinkID_Feedback,
    kMFLinkID_FeedbackFeatureRequest,
    kMFLinkID_FeedbackBugReport,
    kMFLinkID_AuthorizeAccessibilityHelp,
    kMFLinkID_GuidesAndCommunity,
    kMFLinkID_Guides,
    kMFLinkID_CapturedButtonsGuide,
    kMFLinkID_CapturedScrollWheelsGuide,
    kMFLinkID_VenturaEnablingGuide,
};

@implementation Links

    + (NSString *) link: (MFLinkID)linkID {
        
        /// Validate
        if (runningDebugMode() && linkID) {
            bool isKnown = 0;
            for range(i, arrcount(_knownMFLinkIDs))
                if ([_knownMFLinkIDs[i] isEqual: linkID])
                    { isKnown = 1; break; }
            mfassert(isKnown, @"Unknown MFLinkID '%@'", linkID);
        }
        
        NSString *result;
        if      (!linkID)                              result = nil;    /// [Jul 2025] Expected for the `"Send Me an Email"` `Hyperlink` on the About tab (which has a code callback opening a sheet instead)[Dec 2026]
        else if (![linkID hasPrefix: @"mmfredirect:"]) result = linkID;
        else {
                                                                                      
            /// Construct a link for our 'redirection service' website.
            ///     For reference, see the redirection service README at `https://github.com/noah-nuebling/redirection-service/tree/main` [Dec 2026]
            
            /// Collect params for the redirection service
            NSString *target = [linkID substringFromIndex: [@"mmfredirect:" length]];
            NSString *message = nil;
            NSString *pageTitle = nil;
            NSDictionary *otherQueryParamsDict = @{ @"locale": MFLocale() };
            
            /// Validate
            mfrequire([target length]);
            
            /// Abbreviate URL percent encoding
            #define percentEscaped(str) [(str) stringByAddingPercentEncodingWithAllowedCharacters: [NSCharacterSet URLQueryAllowedCharacterSet]] /// We use a percent escape specifically for url-queries (Everything after `/?`)
            
            /// Preprocess `otherQueryParamsDict` into a string
            NSMutableString *otherQueryParamsStr = [NSMutableString new];
            for (NSString *key in otherQueryParamsDict) [otherQueryParamsStr appendFormat: @"&%@=%@", percentEscaped(key), percentEscaped([otherQueryParamsDict objectForKey: key])];
            
            /// Construct result
            result = [NSString stringWithFormat: @"https://redirect.macmousefix.com?message=%@&page-title=%@&target=%@%@", percentEscaped(message ?: @""), percentEscaped(pageTitle ?: @""), target, otherQueryParamsStr]; //stringf(@"https://noah-nuebling.github.io/redirection-service?message=%@&page-title=%@&target=%@%@", message, pageTitle, target, otherQueryParamsStr);
            
            /// Clean up
            #undef percentEscaped
        }
        
        /// Log
        DDLogDebug("Links.m: Generated link: %@ -> %@", linkID, result);
        
        /// Return
        return result;
    }

@end
