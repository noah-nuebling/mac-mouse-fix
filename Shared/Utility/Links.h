//
// --------------------------------------------------------------------------
// Links.h
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2024
// Licensed under Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#pragma once

#import <Foundation/Foundation.h>
#import "SharedUtility.h"

///
/// MFLinkID
///     - Constants for all the URLs we're using throughout the app [Dec 2026]
///     - URLs starting with `mmfredirect:` aren't real URLs, they get preprocessed into links for our `redirection-service`. See implementation [Dec 2026]
///     - We're also still using the raw strings (instead of `MFLinkID` constants) from IB. (For `HyperLink`'s `MFLinkID` property. These strings still get fed through this module. [Dec 2026])
///     - Usage consideration: Use `mailto:` links directly, without `mmfredirect:`, since that goes through Safari instead of opening Mail directly (Not sure if stale [Dec 2026])

/// [Dec 2026]
///     Looks like we're still using some raw `mailto:` links directly in some places in code. Did I miss others? Any reason for this?
///         TODO: Collect all urls/links here so it's consistent.

typedef NSString * MFLinkID;

    /** 'macmousefix:...' links */

        #define kMFLinkID_MMFLActivate    @"macmousefix:activate"

    /** General */

        #define kMFLinkID_BuyMeAMilkshake @"mmfredirect:buy-me-a-milkshake" /// Note: We might want to move this link to GitHub Sponsors (https://github.com/sponsors/noah-nuebling) at some point.

    /** Local links (Non-browser links)
        Don't use redirection service for these so the browser isn't opened. */
        
        #define kMFLinkID_MacOSSettingsLoginItems            @"x-apple.systempreferences:com.apple.LoginItems-Settings.extension" /// Note: This is used on the 'is-disabled-toast' toast, which we only need to show on macOS 13 Ventura and later (Because it lets you disable background items from the system settings.)

        /// Notes:
        /// - This is used on the accessibility sheet.
        /// - This link works on pre-Ventura *System Preferences* as well as Ventura-and-later *System Settings*. Evidence that this works pre-Ventura: This link shows up on a GitHub Gist which documents pre-Ventura System Preferences urls: https://gist.github.com/rmcdongit/f66ff91e0dad78d4d6346a75ded4b751
        #define kMFLinkID_MacOSSettingsPrivacyAndSecurity    @"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        #define kMFLinkID_MailToNoah                         @"mailto:noah.n.public@gmail.com"

    /** Main places */

        #define kMFLinkID_Website                    @"https://macmousefix.com/" /// No need for redirection-service since this has javascript to adapt its locale to the user's browser settings, and if we ever change the domain, we'll set up a redirect directly on the page.
        #define kMFLinkID_GitHub                     @"mmfredirect:mmf-github"
        #define kMFLinkID_Acknowledgements           @"mmfredirect:mmf-acknowledgements" /// https://github.com/noah-nuebling/mac-mouse-fix/blob/master/Acknowledgements.md
        #define kMFLinkID_HelpTranslate              @"mmfredirect:mmf-localization-contribution" /// [Jul 2025] I kinda wanna rename `mmf-localization-contribution` to `mmf-help-translate` but I'm not sure we've used it somewhere already.

    /** Feedback */

        #define kMFLinkID_Feedback               @"mmfredirect:mmf-feedback"
        #define kMFLinkID_FeedbackFeatureRequest @"mmfredirect:mmf-feedback-feature-request" /// https://noah-nuebling.github.io/mac-mouse-fix-feedback-assistant/?type=feature-request
        #define kMFLinkID_FeedbackBugReport      @"mmfredirect:mmf-feedback-bug-report"      /// https://noah-nuebling.github.io/mac-mouse-fix-feedback-assistant/?type=bug-report

    /** Help */

        #define kMFLinkID_AuthorizeAccessibilityHelp @"mmfredirect:mmf-authorize-accessibility-help" /// This link is opened when clicking `Help` on the Accessibility Sheet. Update: [Oct 2025] Removed that link now. Reasoning: I haven't ever seen the bug since we installed the automatic fix in 2.2.2, and there haven't been any (on-topic) comments on the Guide since then. If there are problems, people can access help from elsewhere. See note `MMF - Discontinuing GitHub Discussions.md`.

    /** Guides */

        #define kMFLinkID_GuidesAndCommunity        @"mmfredirect:mmf-guides-and-community" /// Note: This link is found under `Help > View Guides or Ask the Community` and links to the GitHub Discussions page (as of Sep 2024) I'm not sure it makes sense to put this in the redirection-service, as it's very specific.
        #define kMFLinkID_Guides                    @"mmfredirect:mmf-guides"
        #define kMFLinkID_CapturedButtonsGuide      @"mmfredirect:mmf-captured-buttons-guide"
        #define kMFLinkID_CapturedScrollWheelsGuide @"mmfredirect:mmf-captured-scroll-wheels-guide"

        #define kMFLinkID_VenturaEnablingGuide      @"mmfredirect:mmf-ventura-enabling-guide"

/// Collect all the known ones. Update this (in the `.m` file when adding new `MFLinkID`s)
///     (For validation of the IB values, kinda unnecessary [Dec 2026])
extern MFLinkID _knownMFLinkIDs[];

/// Main interface
@interface Links : NSObject
    + (NSString *) link: (MFLinkID)linkID; /// Resolves `mmfredirect:` URLs, leaves others unchanged [Dec 2026]
@end
