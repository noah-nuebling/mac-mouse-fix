//
// --------------------------------------------------------------------------
// LocalizationScreenshots.swift
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2024
// Licensed under Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

import XCTest
import Vision

final class LocalizationScreenshotClass: XCTestCase {
    
    ///
    /// Constants
    ///
    
    /// Keep-in-sync with .app
    let localized_string_annotation_activation_argument_for_screenshotted_app = "-MF_ANNOTATE_LOCALIZED_STRINGS"
    
    /// Keep in sync with .xcloc format
    let xcode_screenshot_taker_outputted_metadata_filename = "localizedStringData.plist"
    typealias LocalizedStringData = [LocalizedStringDatum] /// localizedStringData.plist, which is found inside .xcloc screenshot folders, has this structure
    struct LocalizedStringDatum: Encodable {
        /// Core information
        let stringKey: String
        var screenshots: [Screenshot]
        struct Screenshot: Encodable {
            let name: String
            let frame: String /// Encoding of NSRect describing where the localized ui string associated with `stringKey` appears in the screenshot.
        }
        /// These fields can be whatever I think.
        let tableName: String
        let bundlePath: String
        let bundleID: String
    }
    
    func repoRoot() -> String { return (NSString(#file).deletingLastPathComponent as NSString).deletingLastPathComponent }
    
    ///
    /// Internal datatypes
    ///
    
    struct ScreenshotAndMetadata : CustomStringConvertible {
    
        /// [Aug 2025] Swift/objc discussion: The whole reason I wrote LocalizationScreenshots.swift in Swift was because defining complex nested/serializable datastructures like this in objc felt way more cumbersome. But now we have MFDataClass, which would be much nicer to work with than this! Problems with the Swift approach: The struct names are too short/context-less without the namespace prefix, but extremely long with the namespace prefixes. Doesn't display well in the debugger due to length (`Localization_Screenshot_Taker.LocalizationScreenshotClass.ScreenshotAndMetadata.Metadata.Frame.String_.XCStringsData`). Harder to grep for. ... Do namespaces just duck or am I using them wrong?
        
        var description: String { ScreenshotAndMetadata_description_from_key_value_pairs([("screenshot", screenshot), ("metadata", metadata)]) } /// [Aug 2025] Define custom descriptions because Swift's are extremely verbose due to namespacing. (Example: `Localization_Screenshot_Taker.LocalizationScreenshotClass.ScreenshotAndMetadata.Metadata.Frame.String_.XCStringsData(key: <...>, table: <...>)`
        let screenshot: XCUIScreenshot
        let metadata: Metadata
        
        struct Metadata : CustomStringConvertible {
            var description: String { ScreenshotAndMetadata_description_from_key_value_pairs([("screenshotName", screenshotName), ("snapshotTree", "<description prolly to long and not useful>"), ("screenshotAnnotations", screenshotAnnotations)]) }
            let screenshotName: String
            let screenshotFrame: NSRect                     /// [Aug 2025] Position of the screenshot relative to the screen. Used to convert frames of `XCUIElementSnapshot`s into screenshot-space.
            let snapshotTree: TreeNode<XCUIElementSnapshot> /// [Aug 2025] Only used for `testTakeScreenshots_Documentation()`, not for `testTakeScreenshots_Localization()` – Should we use the same datastructure for both?
            let screenshotAnnotations: [Frame]
            
            struct Frame : CustomStringConvertible {
                var description: String { ScreenshotAndMetadata_description_from_key_value_pairs([("frame", frame.debugDescription), ("localizableStringsInFrame", localizableStringsInFrame)]) }
                let frame: NSRect
                let localizableStringsInFrame: [String_] /// [Aug 2025] Why can there be multiple `String_`s per `Frame`? – This happens if one AXUIElement has multiple 'attributes' containing localizable strings. (E.g. tooltips are stored in a separate attribute)
                
                struct String_ : CustomStringConvertible {
                    var description: String { ScreenshotAndMetadata_description_from_key_value_pairs([("uiString", uiString), ("stringAnnotations", stringAnnotations)]) }
                    let uiString: String
                    let stringAnnotations: [XCStringsData] /// [Aug 2025] Why can there be multiple `XCStringsData`s per `String_`? – This happens if a uiString is stitched together from multiple localizer-facing strings
                    
                    struct XCStringsData : CustomStringConvertible {
                        var description: String { ScreenshotAndMetadata_description_from_key_value_pairs([("key", key), ("table", table)]) }
                        let key: String
                        let table: String
                        let uiString: String    /// [Sep 2025] This is the exact string as it appears in the UI (including %@ substitutions)
                    }
                }
            }
        }
    }
    
    ///
    /// Global vars
    ///
    
    var appSnap: XCUIElementSnapshot? = nil /// This probably get out of date when the app state changes
    var appAXUIElement: AXUIElement? = nil  /// This doesn't get out of date I think
    var _app: XCUIApplication? = nil
    var app: XCUIApplication? {
        get { _app }
        set {
            _app = newValue
            appSnap = try! app!.snapshot()
            appAXUIElement = getAXUIElementForXCElementSnapshot(appSnap!)!.takeUnretainedValue()
        }
    }
    var alreadyLoggedHitTestFailers: [AXUIElement] = []
    
    ///
    /// (shared) (f)unctions between different screenshot-taking tests
    ///
    func sharedf_mainapp_url() -> URL  { return URL(fileURLWithPath: XCUIApplication().value(forKey: "path") as! String) }
    func sharedf_helper_url() -> URL   { return sharedf_mainapp_url().appendingPathComponent("Contents/Library/LoginItems/Mac Mouse Fix Helper.app") }
    
    func sharedf_validate_that_main_app_is_enabled(_ window: XCUIElement, _ toolbarButtons: XCUIElementQuery) {
        
        /// [Aug 2025] We launch the helper manually and only check that the mainApp has connected to the helper here. (Instead of trying to enable the helper through the mainApp UI)
        ///     This lets us pass launchArguments to the helper (not sure that's always necessary / overcomplicates things tho)
        
        if (!toolbarButtons["scrolling"].isEnabled) {
            XCTFail("Error: The app does not seem to be enabled, the test should do this automatically")
        }
    }
    
    func sharedf_do_test_intro(outputDir: String?, fallbackTempDirName: String?) -> URL {
        
        /// Configure test
        self.continueAfterFailure = false
        
        /// Get output folder
        var outputDir_URL: URL? = nil
        XCTContext.runActivity(named: "Get Output Folder") { activity in
            if let outputDir {
                outputDir_URL = URL(fileURLWithPath: outputDir).absoluteURL
            }
            else if let fallbackTempDirName {
                outputDir_URL = FileManager().temporaryDirectory.appending(component: fallbackTempDirName)
                DDLogInfo("No output directory provided. Using \(outputDir_URL!) as a fallback.")
            }
            else { fatalError() }
        }
        guard let outputDir_URL else { fatalError() }
        
        /// Check ax permissions
        ///     ([Aug 2025] We need AX permissions because we dive into the AX stuff underlying the XCUI stuff for some things (See AXUIElementCopyAttributeNames()])
        let isTrusted = AXIsProcessTrustedWithOptions(nil);
        assert(isTrusted)
        
        /// Return
        return outputDir_URL
    }
    
    func sharedf_find_elements_for_navigating_main_app() -> (NSScreen, XCUIElement, XCUIElementQuery, XCUIElement) {
        let screen = NSScreen.main!
        let window = app!.windows.firstMatch
        let toolbarButtons = window.toolbars.firstMatch.children(matching: .button) /// `window.toolbarButtons` doesn't work for some reason.
        let menuBar = app!.menuBars.firstMatch
        return (screen, window, toolbarButtons, menuBar)
    }
    
    func sharedf_hide_other_apps() { /// [Sep 2025] Useful for pretty screenshots
        sharedf_do_apple_script(scriptText: """
        tell application "System Events"
            keystroke "h" using {command down, option down}
        end tell
        """)
    }
    func sharedf_unhide_other_apps() { /// [Jan 2026] Credits to Claude
        sharedf_do_apple_script(scriptText: """
        tell application "System Events"
            set visible of every process to true
        end tell
        """)
    }
    

    func _mfscale(_ x: Double, _ from: (Double, Double), _ to: (Double, Double)) -> Double { /// Reimplementation of Math.scale() without dependencies [Dec 2025]
        assert(false); /// Unused
        let unit = (x - from.0) / (from.1 - from.0)
        return (unit * (to.1 - to.0)) + to.0
    }

    func sharedf_position_main_app_window(_ screen: NSScreen, _ window: XCUIElement) {
        
        /// Define `menuBarOffset`  – the distance between the top of the window and the menuBar.
        ///     What value to choose?
        ///         Set to 30.0 -> hide menuBar from screenshots – looks prettier.
        ///         Problem: Slightly cuts off one of the menus when running `func testTakeScreenshots_Localization` on my M1 MBA at default screen resolution on macOS 26 Tahoe [Dec 2025]
        ///         Solution: Set to 0.0  [Dec 2025]
        let menuBarOffset = 0.0
        
        let flippedVisibleFrameMinY = NSScreen.screens[0].frame.height - screen.visibleFrame.maxY /// AppleScript coordinates start at the top of the screen, NSScreen coordinates start at the bottom, so we need to flip.
        
        let targetWindowPosition = NSMakePoint(
            screen.visibleFrame.midX - window.frame.width/2.0, /// Just center the window horizontally
            flippedVisibleFrameMinY + menuBarOffset
        )
        sharedf_do_apple_script(scriptText: """
        tell application "System Events"
            set position of window 1 of process "Mac Mouse Fix" to {\(targetWindowPosition.x), \(targetWindowPosition.y)}
        end tell
        """)
    }
    
    func sharedf_clt(_ command_and_args: String) {
        
        do {
            let process = try Process.run(URL(fileURLWithPath: "/bin/sh") , arguments: ["-c", command_and_args], terminationHandler: nil)
            process.waitUntilExit()
        }
        catch { fatalError() }
        
    }
    
    func sharedf_do_apple_script(scriptText: String) {
        let appleScript = NSAppleScript(source: scriptText)
        var error: NSDictionary? = nil
        appleScript?.executeAndReturnError(&error)
        assert(error == nil)
    }
    
    struct StringLocation {
        var uiString: String
        var roughBoundingBox: NSRect?
        var exactBoundingBox: NSRect?
    }
    func sharedf_find_exact_bounding_boxes_using_ocr(_ screenshotAndMetadata: ScreenshotAndMetadata, desiredKeys: [String]) throws -> [StringLocation] {
        
        var result = [StringLocation]() /// Capacity: desiredKeys.count - one result per desiredKey
        
        /// Extract the `roughBoundingBox`es and `uiStrings` for the `desiredKeys` from the `screenshotAndMetadata`
        outerLoop: for annotation in screenshotAndMetadata.metadata.screenshotAnnotations {
            for localizableStringInFrame in annotation.localizableStringsInFrame {
                for stringAnnotation in localizableStringInFrame.stringAnnotations {
                    for desiredKey in desiredKeys {
                        if desiredKey == stringAnnotation.key {
                            result.append(StringLocation.init(
                                uiString: stringAnnotation.uiString,
                                roughBoundingBox: MFCGRectFlip(annotation.frame, screenshotAndMetadata.screenshot.image.size.height))) /// [Aug 2025] Flip the frame cause the VNImage framework expects that.`
                            continue outerLoop;
                        }
                    }
                }
            }
        }
        assert(result.count == desiredKeys.count)
        
        /// Create `VNImageRequestHandler`
        let requestHandler = VNImageRequestHandler(cgImage: screenshotAndMetadata.screenshot.image.cgImage(forProposedRect: nil, context: nil, hints: nil)!)
        
        /// Use OCR to find the `result[i].exactBoundingBox` for each of the `desiredKeys`
        ///     On **OCR flakiness** [Dec 2026]:
        ///         On `regionOfInterestInsetsForRetryAttempts`:
        ///             It looks like retrying with different regionOfInterest solves the flakiness [Dec 2026]
        ///                 For example: In arabic `'الزر الأوسط'` the first (rightmost) only got picked up by OCR sometimes. (Claude says the regionOfInterest and the image scaling could affect it, seemingly at random)
        ///         Alternatives that don't work:
        ///             Also tried setting `request.recognitionLevel` and `request.usesLanguageCorrection` but it made no difference. [Dec 2026]
        ///         History:
        ///             We used to scan the whole image via OCR and then filter by region after because we didn't understand the regionOfInterest API. (See FB20053876 notes below [Dec 2026])
        ///             With that mechanism, we increased the margin around the `roughBoundingBox` more and more to recognize text better that OCR gave boundingBoxes with large margins that ended up a little larger than our roughBoundingBox. That's probably not relevant for our new regionOfInterest mechanism anymore. (Assuming that the roughBoundingBox always fully encapsulates the text, which I think it does.)
        ///                 With that mechanism we ended up increasing to -6 for German, then -16 for Turkish and later -20. (Detailed notes deleted) [Dec 2026]
        
        for i in 0..<desiredKeys.count {
        
            /// Abbreviate imageSize
            let imageSize = screenshotAndMetadata.screenshot.image.size;
            
            var matchingCandidate: VNRecognizedText? = nil
            var rangeOfSearchedStringInMatchingCandidate: Range<String.Index>? = nil
            var regionOfInterestForMatchingCandidate: CGRect? = nil
            var debug_failedTopCandidates: Array<String> = Array()
            
            let regionOfInterestInsetsForRetryAttempts: [Double] = [0, -1, -2, -3, -4, -5, -6, -7, -8, -9, -10]
            iterateRegionsOfInterest: for r in 0..<regionOfInterestInsetsForRetryAttempts.count {
                
                
                /// Create `VNRecognizeTextRequest`
                ///     Ideas: we could pass in more information like `recognitionLanguages`, `usesLanguageCorrection`, `customWords`. But this works fine. [Sep 2025]
                let request = VNRecognizeTextRequest(completionHandler: nil); do {
                    request.automaticallyDetectsLanguage = true
                    var regionOfInterest = result[i].roughBoundingBox!
                    regionOfInterest = regionOfInterest.insetBy(dx: regionOfInterestInsetsForRetryAttempts[r], dy: regionOfInterestInsetsForRetryAttempts[r])
                    request.regionOfInterest = VNNormalizedRectForImageRect(regionOfInterest, Int(ceil(imageSize.width)), Int(ceil(imageSize.height))) /// [Dec 2026] Should we use ceil here?
                                                    .intersection(CGRect(x: 0, y: 0, width: 1, height: 1)) /// Clip the region to be inside the image, otherwise the API can crash says Opus 5.5 [Dec 2026]
                }
                
                /// Perform the `request` using the `requestHandler`
                try requestHandler.perform([request])
                
                /// Iterate results, find OCR `candidate` that matches our `uiString`
                iterateRequestResults: for requestResult in request.results! as [VNRecognizedTextObservation] { /// I think `request.results.count` should only be `> 1` if there are somehow multiple textFields in the regionOfInterest (aka the `roughBoundingBox`) ? Update: Does seem to happen. Maybe we could check the overlap to find the better candidate? Now we just pick the first one. Should be fine. [Dec 2026]
                    
                    /// Get the OCR `candidate` that matches our `uiString` (Reminder: OCR is only searching inside the `regionOfInterest`)
                    /// We search without diacritics. Reason: OCR is stripping or misrecognizing the Czech diacritics (háčky and čárky) [Dec 2025]
                    ///     Old notesNotes:
                    ///         Using `String.range(of:options: .diacriticInsensitive)` works for Czech but not Turkish for some reason.
                    ///             Have to manually strip diacritics using `String.folding()`.
                    ///             Update:
                    ///                 - Using `String.folding()` gives wrong ranges for Spanish
                    ///                 - `String.range(of:options: .diacriticInsensitive)` works for Turkish now! (No clue what happened)
                    var candidate: VNRecognizedText? = nil
                    var rangeOfSearchedStringInCandidate: Range<String.Index>? = nil
                    for candidate_ in requestResult.topCandidates(999) as [VNRecognizedText] {
                        rangeOfSearchedStringInCandidate = candidate_.string.range(of: result[i].uiString, options: .diacriticInsensitive)
                        if rangeOfSearchedStringInCandidate != nil { candidate = candidate_; break; }
                        //if ((true)) { print("sharedf_find_exact_bounding_boxes_using_ocr: (\(result[i].uiString)) Searched in candidate using normalized strings: searchedStr: '\(searchedStr)', candidateStr: '\(candidateStr)', searchedStrRange: \(rangeOfSearchedStringInCandidate?.description ?? "(null)")") }
                    }
                    if (candidate == nil) { /// No matching OCR candidate
                        debug_failedTopCandidates.append(requestResult.topCandidates(1).first!.string)
                    }
                    else { /// Found matching OCR candidate
                        matchingCandidate = candidate;
                        rangeOfSearchedStringInMatchingCandidate = rangeOfSearchedStringInCandidate;
                        regionOfInterestForMatchingCandidate = request.regionOfInterest;
                        break iterateRegionsOfInterest;
                    }
                }
            }
            
            if (matchingCandidate == nil) { fatalError("No piece of recognized text found that matches '\(result[i].uiString)' in region \(result[i].roughBoundingBox!) of image \(screenshotAndMetadata.screenshot). OCR topCandidates in this region: \(debug_failedTopCandidates). regionOfInterest insets tried: \(regionOfInterestInsetsForRetryAttempts)") }
            
            /// Extract the boundingBox from the candidate
            var boundingBox: CGRect
            do {
                /// Get the `.uiString`'s `boundingBox` in the image.
                boundingBox = try matchingCandidate!.boundingBox(for: rangeOfSearchedStringInMatchingCandidate!)!.boundingBox
            
                /// Convert the `boundingBox` to image coords (before, it's relative to the `.regionOfInterest`)
                ///     Earlier, I didn't know that the result is relative to `.regionOfInterest` causing me to write FB20053876 [Dec 2026]
                boundingBox = VNImageRectForNormalizedRectUsingRegionOfInterest(boundingBox, Int(ceil(imageSize.width)), Int(ceil(imageSize.height)), regionOfInterestForMatchingCandidate!)
                    
                /// Tweak the `boundingBox` to match the text in the image better [Dec 2026]
                if (false) {
                    /// The OCR tends to make the frames a bit too small on the Y-axis so we use the `roughBoundingBox`'s values for that.
                    ///     Actually, This doesn't work if the roughBoundingBox contains more than one line (happens in Turkish) [Dec 2025]
                    boundingBox.origin.y    = result[i].roughBoundingBox!.origin.y
                    boundingBox.size.height = result[i].roughBoundingBox!.size.height
                } else {
                    boundingBox.origin.y    -= 5;           /// [Dec 2026] Hardcoded these values earlier with no explanation. Do they still work the exact same now that we're using `.regionOfInterest`?
                    boundingBox.size.height += 5 * 2;
                }
                    
            }
            
            /// Assign result
            var r = result[i]
            r.exactBoundingBox = boundingBox;
            result[i] = r
            
            /// Log
            print("sharedf_find_exact_bounding_boxes_using_ocr: (\(result[i].uiString)) Recognized text. (Text: '\(matchingCandidate!.string)') (Matching bounding box \(boundingBox)).")
        }
        
        return result
    }
    
    func sharedf_snapshot_frame_to_screenshot_frame(_ snapshot_frame: NSRect, screenshot_frame_in_screen: NSRect) -> NSRect {
        
        /// Convert from the frame of an `XCUIElementSnapshot` into the frame of that element in a screenshot of the app.
        ///     [Sep 2025] The result seems to be exactly the frame that an .xcloc file expects. For other APIs (like VNImage) we need to apply `MFCGRectFlip()` before passing these frames in.
        
        /// Convert from screen coordinate system to screenshot's coordinate system
        ///     This is a few pixels off from what I measured with PixelSnap 2 and the values in Interface Builder, but that should be ok.
        
        var frame = snapshot_frame
        frame = NSRect(x: frame.minX - screenshot_frame_in_screen.minX,
                       y: frame.minY - screenshot_frame_in_screen.minY,
                       width: frame.width,
                       height: frame.height)
        
        /// Scale to screenshot resolution
        ///     The screenshot will usually have double resolution compared the internal coordinate system. Retina stuff I think.
        let bsf = NSScreen.screens[0].backingScaleFactor /// Not sure it matters which screen we use.
        frame = NSRect(x: bsf*frame.minX,
                       y: bsf*frame.minY,
                       width: bsf*frame.width,
                       height: bsf*frame.height)
        
        return frame
    }

    func _sharedf_take_toast_screenshot(screenshotName: String) -> ScreenshotAndMetadata? {
        
        /// Take screenshot of already-displaying toast
        
        /// TEST
        //                print("lastWasToast: \(lastWasToast)")
        //                let snap = try! self.app!.snapshot()
        //                let tree = TreeNode.tree(withKVCObject: snap, childrenKey: "children")
        //                let toastWindowSnap = try! self.app!.dialogs["axToastWindow"].firstMatch.snapshot()
        //                let toastWindowScreenshot = self.app!.dialogs["axToastWindow"].firstMatch.screenshot()
        //                let testExist = self.app!.dialogs["axToastWindow"].firstMatch.exists
        
        /// Find transient window
        ///     Explanation for .isHittable usage:
        ///         When we fade out the toasts, we just set their alphaValue to 0, but they still exist in the view- and accessibility-hierarchy.
        ///         When the alphaValue is 0, `.isHittable` becomes false. That is it the easiest way I found to discern whether a toast is actually being displayed.
        var isToast = false
        var isPopover = false
        var isSheet = false
        
        var retryCount = 0;
        let maxRetries = 5;
        var transientUIElement: XCUIElement? = nil
        while (true) {
            transientUIElement = self.app!.dialogs["axToastWindow"].firstMatch /// Check for toast
            if transientUIElement!.exists && transientUIElement!.isHittable {
                isToast = true
            } else {
                transientUIElement = self.app!.popovers.firstMatch /// Check for popover
                if transientUIElement!.exists && transientUIElement!.isHittable {
                    isPopover = true
                } else {
                    transientUIElement = self.app!.sheets.firstMatch /// Check for sheet
                    if transientUIElement!.exists && transientUIElement!.isHittable {
                        isSheet = true
                    } else {
                        if retryCount < maxRetries {
                            retryCount += 1
                            print("_sharedf_take_toast_screenshot found no toast. Retrying (since it sometimes times out) (\(retryCount))")
                            continue
                        } else {
                            assert(false, "_sharedf_take_toast_screenshot: No transient UI element found.")
                        }
                    }
                }
            }
            break
        }
        
        let result: ScreenshotAndMetadata?
        
        if isToast {
            
            /// Take toast screenshot
            result = self.takeLocalizationScreenshot(of: transientUIElement!, name: screenshotName)
            
            /// Dismiss toast
            /// Note:
            ///     We don't have to do this between toasts, because toasts automatically dismiss themselves before another toast comes in.
            ///     Leveraging would allow us to speed up the test runs.
            ///     Problem is that when we don't dismiss the toast that makes the isToast, isSheet, isPopover detection more difficult.
            self.hitEscape()
            self.coolWait()
            
        } else if isPopover || isSheet {
            
            /// Take sheet screenshot
            result = self.takeLocalizationScreenshot(of: transientUIElement!, name: screenshotName)
            
            /// Dismiss sheet
            self.hitEscape()
            self.coolWait()
            
        } else {
            fatalError()
        }
        
        return result
    }
    
    func sharedf_take_button_5_captured_toast_screenshot(screenshotName: String) -> ScreenshotAndMetadata? {
        
        MFMessagePort.sendMessage(
            "showCaptureToast",
            withPayload: [
                "before" : Set([]),
                "after" : Set([5])
            ] as NSDictionary,
            toRemotePort: kMFBundleIDApp,
            waitForReply: false
        )
        self.coolWait()
        
        let result = _sharedf_take_toast_screenshot(screenshotName: screenshotName)
        return result
        
    }
    
    func sharedf_take_toast_screenshots(_ toastSection: String, _ screenshotNameFormat: String) -> [ScreenshotAndMetadata?] {
        
        /// Take screenshots of all the toasts in a specific section of the app [Sep 2025]
        
        var toastScreenshots = [ScreenshotAndMetadata?]()
        var i = 0
        
        while true {
            
            /// Display next toast/sheet/popover
            let moreToastsToGo = MFMessagePort.sendMessage("showNextToastOrSheetWithSection", withPayload: (toastSection as NSString), toRemotePort: kMFBundleIDApp, waitForReply: true)
            self.coolWait() /// Wait for appear animation
            
            /// Take the screenshot
            toastScreenshots.append(_sharedf_take_toast_screenshot(screenshotName: String(format: screenshotNameFormat, i)))
            
            /// Break
            if (moreToastsToGo == nil || (moreToastsToGo! as! NSNumber).boolValue == false) {
                break;
            }
            
            /// Increment
            i += 1
        }
        
        /// Return
        return toastScreenshots
    }

    func sharedf_is_rtl_locale(_ locale: String) -> Bool {
        return Locale.init(identifier: locale).language.characterDirection == .rightToLeft
        //return ["ar", "he", "fa", "ur", ...].contains(locale);
    }
    
    func testTakeScreenshots_Documentation() throws { // TODO: Rename to testTakeScreenshots_ForGuides
        
        // --------------------------
        // MARK: Main - Documentation Screenshots
        // --------------------------
        
        /// [Aug 2025] Writing this for taking screenshots for our `CapturedButtonsMMF3.md` guide.
        ///     Why take these screenshots programmatically? – They update to new macOS / MMF designs, plus we can localize them.
        ///     Main technological difference to `testTakeScreenshots_Localization()`:
        ///         For both, we want screenshots with red rectangles highlighting specific sections. The difference is that here, we need to draw the highlight rectangles on the images ourselves before rendering them out. Whereas for .xcloc files (which  `testTakeScreenshots_Localization()` is for), we just create metadata that tells Xcode where to draw the highlight rectangles.


        let arg_locale =
                ProcessInfo.processInfo.environment["MFENV_SCREENSHOT_LOCALES"] ?? /// This envvar is set by `./run build-markdown` [Oct 2026]
                "ar"                                                               /// Take screenshots for this locale
        var arg_allFilePaths =
                ProcessInfo.processInfo.environment["MFENV_SCREENSHOT_OUTPUT_PATHS"]?.split(separator: ":").map { NSString(string: String($0)).standardizingPath } /// This envvar is set by `./run build-markdown` [Oct 2026]

        let allFilePaths_expected = [                                                                                                                /// Fallback for running the test directly from Xcode. Keep in sync with `_buildmd.py`. (Paths relative to the project-root. `%@` is replaced with the locale code.)
            String(format: "Markdown/Media/Autogenerated/%@/CapturedButtons0.jpg", arg_locale),
            String(format: "Markdown/Media/Autogenerated/%@/CapturedButtons1.jpg", arg_locale),
            String(format: "Markdown/Media/Autogenerated/%@/CapturedButtons2.jpg", arg_locale),
        ]
        //let arg_killApp: true                                                          /// Set false to leave app running for faster iterations.

        arg_allFilePaths = arg_allFilePaths ?? allFilePaths_expected
        assert(arg_allFilePaths == allFilePaths_expected, "Python passed different output file paths than expected by Swift.");

        /// Resolve relative paths
        let arg_allAbsFileUrls = arg_allFilePaths!.map { URL(fileURLWithPath: self.repoRoot() + "/" + $0) }

        /// -----------------------------------------------
        
        /// Define helpers
        let writeImageToFile = { (_ resultImage: NSImage, _ dstURL: URL, fileProperties: [NSBitmapImageRep.PropertyKey : Any]) in
            let cgImage = resultImage.cgImage(forProposedRect: nil, context: nil, hints: [:])!
            let imageRep = NSBitmapImageRep(cgImage: cgImage) /// Could also use `CGImageDestinationCreateWithURL()` – not sure if there are differences - we care about having small, high-quality output (Since I plan to check in these images into git and display them to users in our docs)
            let data = imageRep.representation(using: .jpeg, properties: fileProperties)
            
            try! FileManager.default.createDirectory(at: dstURL.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [:])
            try! data?.write(to: dstURL, options: [.atomic])
        }

        /// [Aug 2025] Override remaps
        /**
                [Aug 2025] defines the following entries for the remapsTable]
                    1. Middle click -> Smart Zoom
                    2. Click Button 5 + Click Middle Button -> Mission Control
                    3. Click Button 4 -> Launchpad
                    4. Click and Drag Button 4 -> Scroll & Navigate
                
                We plan to use this in the CapturedButtonsGuideMMF3.md
                    There we plan to use two screenshots with the same base pic with different highlights:
                        1. First pic highlighted the first occurence of Middle Button, Button 5, and Button 4
                        2. The second pic highlighted 'Button 4' and the two '-' buttons under 'Button 4'

                TODOs:
                - Generate the screenshots programmatically
                - DELETE unnecessary comments above
             */
        
        do {
            /// Sidenote:
            ///     [Aug 2025] I tried to define `CapturedButtonsGuideMMF3_ScreenshotRemaps` as Swift by converting the plist to Swift source code via plutil, but plutil converted empty dict to empty array which made MMF crash.
        
            let configURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!.appending(path: "/com.nuebling.mac-mouse-fix/config.plist")
            let remapsOverrideURL = URL(fileURLWithPath: currentFilePath().deletingLastPathComponent + "/CapturedButtonsGuideMMF3_ScreenshotRemaps.plist")

            let remaps = NSDictionary(contentsOf: remapsOverrideURL)!                                      /// Read
            var config = NSDictionary(contentsOf: configURL)?.mutableCopy() as! NSMutableDictionary        /// Read
            config["Remaps"] = remaps["Remaps"]                                                            /// Modify
            try config.write(to: configURL)                                                                /// Write
        }
        
        /// Do test intro
        let outputDir = sharedf_do_test_intro(outputDir: nil, fallbackTempDirName: "MF_DOC_SCREENSHOT_TEST")

        let locale = arg_locale
        do {

            /// Launch main app.
            let mainApp = sharedf_launch_app(
                url: sharedf_mainapp_url(),
                args: [
                    localized_string_annotation_activation_argument_for_screenshotted_app,
                    "-AppleLanguages", "(\(locale))",
                    "-AppleTextDirection", sharedf_is_rtl_locale(locale) ? "YES" : "NO"
                ],
                env: [:],
                kill_app: true
            )
            
            self.app = mainApp
            
            /// Launch helper app
            let helperApp = sharedf_launch_app(
                url: sharedf_helper_url(),
                args: [
                    localized_string_annotation_activation_argument_for_screenshotted_app,
                    "-AppleLanguages", "(\(locale))",
                    "-AppleTextDirection", sharedf_is_rtl_locale(locale) ? "YES" : "NO"
                ],
                env: [:],
                kill_app: true
            )
            
            /// Validate
            ///     NOTE: This has an exact copy inside `func testTakeScreenshots_Localization` [Dec 2025]
        assert(helperApp.state != .notRunning && mainApp.state != .notRunning, "One of the apps is not running. It probably crashed. This can currently happen if the Helper doesn't have accessibility permissions [Dec 2025, macOS 26.2 Tahoe]. helperApp.state: \(XCUIApplicationState_ToString(helperApp.state)), mainApp.state: \(XCUIApplicationState_ToString(mainApp.state))")
            
            
            /// Find elements
            let (screen, window, toolbarButtons, menuBar) = sharedf_find_elements_for_navigating_main_app()
                
            /// Navigate to the buttons tab
            do {
                
                /// Validate mainApp enabled
                sharedf_validate_that_main_app_is_enabled(window, toolbarButtons)
                
                /// Switch to buttons tab
                toolbarButtons["buttons"].click()
                coolWait()
                
                /// Dismiss restoreDefaultsPopover, in case it pops up.
                ///     [Aug 2025] Copied from `navigateAppAndTakeScreenshots()`. Not sure if necessary here.
                hitEscape()
                coolWait()
            }
            
            /// Take Screenshots
            do {
            
                /// Reveal Desktop
                ///     -> Nicer looking screenshots
                sharedf_hide_other_apps()
                
                /// Find navigation elements
                let (screen, window, toolbarButtons, menuBar) = sharedf_find_elements_for_navigating_main_app()
                
                /// Center window
                sharedf_position_main_app_window(screen, window)
                
                /// Take screenshot of capture toast
                do {
                    let screenshotAndMetadata: ScreenshotAndMetadata? = sharedf_take_button_5_captured_toast_screenshot(screenshotName: "CaptureToast Screenshot for Documentation")
                    guard let screenshotAndMetadata else { fatalError() }
                    writeImageToFile(screenshotAndMetadata.screenshot.image, arg_allAbsFileUrls[0], [.compressionFactor : 1.0]) /// [Sep 2025] Elsewhere we're using `.compressionFactor : 0.0` but that looks to artifact-y here (Color banding is crazy) ... Update: It's not much better with `[.compressionFactor : 1.0]`
                }
                /// Take screenshots with bounding boxes
                do {
                    var screenshotAndMetadata: ScreenshotAndMetadata? = takeLocalizationScreenshot(of: window, name: "ButtonsTab Screenshot For Documentation")
                    print("doc screenshot (and metadata): \(screenshotAndMetadata!)")
                    let image = screenshotAndMetadata!.screenshot.image /// Shorthand for later
                    
                    /// Highlight boxes
                    
                    /// keys we prolly wanna highlight:
                    ///     First screenshot:
                    ///     - trigger.y.group-row.button-name.middle
                    ///     - trigger.y.group-row.button-name.numbered
                    ///     - trigger.substring.button-name.numbered
                    ///     Second screenshot:
                    ///     - trigger.y.group-row.button-name.numbered
                    ///     - The two minus buttons (Don't have localized strings attached to them I think)
                    
                    /// Find boundingBoxes
                    
                    var boundingBoxes1 = [NSRect]()
                    var boundingBoxes2 = [NSRect]()
                    
                    do {
                        /// boundingBoxes for first image
                        do {
                            /// Highlight the first appearance of "Middle Button", "Button 5" and "Button 4", respectively
                            let searchedStrings = try sharedf_find_exact_bounding_boxes_using_ocr(screenshotAndMetadata!, desiredKeys: [
                                "trigger.y.group-row.button-name.middle",
                                "trigger.substring.button-name.numbered",
                                "trigger.y.group-row.button-name.numbered",
                            ])
                            for string in searchedStrings {
                                boundingBoxes1.append(string.exactBoundingBox!)
                            }
                        }
                        
                        /// boundingBoxes for second image
                        do {
                            
                            /// Highlight the "Button 4" groupRow
                            let locatedLocalizedStrings = try sharedf_find_exact_bounding_boxes_using_ocr(screenshotAndMetadata!, desiredKeys: [
                                "trigger.y.group-row.button-name.numbered"
                            ])
                            assert(locatedLocalizedStrings.count == 1)
                            boundingBoxes2.append(locatedLocalizedStrings[0].exactBoundingBox!)
                            
                            /// Highlight the '-' buttons below the "Button 4" groupRow
                            for node in screenshotAndMetadata!.metadata.snapshotTree.depthFirstEnumerator() {
                                let node = node as! TreeNode<XCUIElementSnapshot>
                                let elementSnapshot = node.representedObject!
                                if (elementSnapshot.elementType == .button && elementSnapshot.identifier == "deleteButton") {
                                    var frame = sharedf_snapshot_frame_to_screenshot_frame(elementSnapshot.frame, screenshot_frame_in_screen: screenshotAndMetadata!.metadata.screenshotFrame)
                                    frame = MFCGRectFlip(frame, screenshotAndMetadata!.screenshot.image.size.height)
                                    if locatedLocalizedStrings[0].exactBoundingBox!.maxY < frame.minY { continue } /// We only wanna highlight the `deleteButton`s *below* the "Button 4" group row
                                    frame = frame.insetBy(dx: -5, dy: -5)                                          /// Put small margin around the highlighted element for better visuals
                                    boundingBoxes2.append(frame)
                                }
                            }
                        }
                    }
                    
                    /// Create images with markup and write them to file
                    let allBoundingBoxes = [[], boundingBoxes1, boundingBoxes2]
                    for i in 1...2 {
                    
                        /// Draw the images (with boundingBoxes)
                        let resultImage = NSImage.init(size: image.size, flipped: false) { rect in
                            image.draw(in: rect)
                            for var frameToHighlight in allBoundingBoxes[i] {
                                NSColor.systemRed.setStroke()
                                let rectPath = NSBezierPath()
                                rectPath.lineWidth = 3
                                frameToHighlight = frameToHighlight.insetBy(dx: -rectPath.lineWidth/2, dy: -rectPath.lineWidth/2) /// Make the line appear *outside* the frame
                                rectPath.appendRect(frameToHighlight)
                                rectPath.stroke()
                            }
                            return true
                        }
                        /// Write the images to file
                        writeImageToFile(resultImage, arg_allAbsFileUrls[i], [.compressionFactor : 0.0]) /// Lowest quality. TODO: Optimize. Idea: Downscale and compress less? || Also remember the .writeImageToFile call above
                    }
                    NSWorkspace.shared.activateFileViewerSelecting(arg_allAbsFileUrls)
                }
            }
        }
        
        /// Unhide other apps
        sharedf_unhide_other_apps()
    }
    
    func sharedf_launch_app(url: URL, args: [String], env: [String: String], kill_app: Bool) -> XCUIApplication {
        
        /// Log
        ///     (This just hanged and, logging here would've helped figure out what's going wrong faster [Dec 2026])
        print("sharedf_launch_app: Launching app... (\(url))")
        
        func _remoteMessagePortForAppURL(_ url: URL) -> String { /// Helper
            let remotePort: String
            if (url == sharedf_mainapp_url())       { remotePort = kMFBundleIDApp }
            else if (url == sharedf_helper_url())   { remotePort = kMFBundleIDHelper }
            else                                    { remotePort = ""; assert(false); }
            return remotePort;
        }
        
        var result: XCUIApplication
        
        if (!kill_app) {
            
            /// `kill_app` does 2 things:
            ///     1. kills the app after the testrunner quits.
            ///     2. kills already-running app instance before attaching the testrunner
            ///  –> This is the default `XCUIApplication` behavior
            ///  The goal of `!kill_app` is to help speed-up iteration during development.
            
            let alreadyRunning = XCUIApplication(url: url).state == .notRunning
            if alreadyRunning || true { /// Open even if already running, to bring it to the foreground. Otherwise I see weird errors on .click() later [Sep 4 2025]
                let config = NSWorkspace.OpenConfiguration()
                config.arguments = args
                config.environment = env
                let semaphore = DispatchSemaphore(value: 0)
                NSWorkspace.shared.openApplication(at: url, configuration: config) { runningApp, err in semaphore.signal() }
                semaphore.wait() /// Wait until the app has opened.
            }
            var xcapp: XCUIApplication
            while (true) { /// Wait some more (not sure why this is necessary) [Sep 2025, Tahoe Beta 8]
                xcapp = XCUIApplication(url: url)
                if xcapp.state != .notRunning { break }
            }
            
            /// FOOTGUN PROTECTION – Check that the already-running app has matching env and args to the params of this function (`-AppleLanguages`, `-MF_ANNOTATE_LOCALIZED_STRINGS`, etc.)
            do {
                
                /// Get real env and args via MFMessagePort
                let envAndArgsNS: NSDictionary
                do {
                    var envAndArgs: Any? = nil
                    for i in 0..<5 { /// Think I observed this to be necessary. But shortly after it wasn't. Maybe observed wrong [Dec 2025]
                        print("sharedf_launch_app: getEnvAndArgs – attempt \(i)")
                        envAndArgs = MFMessagePort.sendMessage("getEnvAndArgs", withPayload: nil, toRemotePort: _remoteMessagePortForAppURL(url), waitForReply: true)
                        if (envAndArgs != nil) { break; }
                    }
                    envAndArgsNS = envAndArgs as! NSDictionary
                }
                
                /// Preprocess real env and args to match the function params.
                let realArgs_WithoutPath = Array((envAndArgsNS["args"] as! Array<String>).suffix(from: 1))
                let realEnv_OnlyOverlappingKeys = (envAndArgsNS["env"] as! NSDictionary).dictionaryWithValues(forKeys: Array(env.keys)) as! [String: String]
                
                /// Compare real env and args with the function params
                let argsMatch  = args == realArgs_WithoutPath;
                let envMatches = env == realEnv_OnlyOverlappingKeys
                if (!argsMatch)  { print("sharedf_launch_app: The running instance of \(url.lastPathComponent) has unexpected args. Expected: \(args). Found: \(realArgs_WithoutPath)"); }
                if (!envMatches) { print("sharedf_launch_app: The running instance of \(url.lastPathComponent) has unexpected env.  Expected: \(env).  Found: \(realEnv_OnlyOverlappingKeys)"); }
                if (!argsMatch || !envMatches) {
                    if !kill_app {
                        print("sharedf_launch_app: env/arg mismatch – Killing the app despite `kill_app: false`")
                        result = sharedf_launch_app(url: url, args: args, env: env, kill_app: true)
                    }
                    else { fatalError("Don't think this can happen. [Dec 2025]") }
                }
            }

            result = xcapp
        }
        else {
            
            /// Remove app from launchd
            if (url == sharedf_helper_url()) {
                sharedf_clt("launchctl remove com.nuebling.mac-mouse-fix.helper")
            }
        
            /// Kill the app if it's not managed by launchd
            ///     (Written by Opus 5.5 [Dec 2026])
            if let bundleID = Bundle(url: url)?.bundleIdentifier {
                for running in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
                    let pid = running.processIdentifier
                    running.forceTerminate()
                    while kill(pid, 0) == 0 { usleep(10_000) } /// Wait until it's actually gone
                }
            }
        
            let xcapp = XCUIApplication(url: url)
            xcapp.launchArguments = args
            xcapp.launchEnvironment = env
            xcapp.launch()
            if (false) { /// (false) because .runningBackground is only every reached by Mac Mouse Fix Helper, not by Mac Mouse Fix. [Dec 2025]
                let succ = xcapp.wait(for: .runningBackground, timeout: 100) /// Launch the app and wait until it has opened
                assert(succ)
            }
            
            result = xcapp
        }
        
        /// Assert that the app is in light-mode
        ///     (So all the screenshots are in lightmode)
        ///     Sidenote: I tried passing `-NSRequiresAquaSystemAppearance YES` commandline arg to force lightmode, but the window background color is off [Dec 2025, macOS 26 Tahoe]
        
        if (MFMessagePort.sendMessage("isDarkMode", withPayload: nil, toRemotePort: _remoteMessagePortForAppURL(url), waitForReply: true) as? NSNumber)?.boolValue != false {
            assert(false, """
                App is running in darkmode (Or the IPC failed). Switch to lightmode before taking screenshots.
                (Choose System Settings > Appearance > Appearance > Light)
                (Use Control-Option-Command-G to rerun the test again)
                """)
        }
        
        return result
    }
    
    ///
    /// Main localizationScreenshot routine
    ///
    
    func testTakeScreenshots_Localization() throws { // TODO: Rename to testTakeScreenshots_ForXclocFiles
        
        // --------------------------
        // MARK: Main - Localization Screenshots
        // --------------------------
        
        
        /// Define args
        struct Args {
            var locale: String
        }
        var args = Args(
            locale:
                ProcessInfo.processInfo.environment["MFENV_SCREENSHOT_LOCALES"] ??              /// This envvar is set by `./run uploadstrings` [Dec 2025]
                "ar"                                                                            /// If you run this testRunner directly, without the envvar set, it will fall back to this hardcoded locale.
        )
        
        /// Do test intro
        let outputDir = sharedf_do_test_intro(
            outputDir:            ProcessInfo.processInfo.environment["MFENV_SCREENSHOT_OUTPUT_DIR"], /// [Sep 2026] envvar passed by `./run uploadstrings`
            fallbackTempDirName:  "MFLocalizationScreenshotsFallbackOutputFolder"
        )
        
        /// Declare result
        var screenshotsAndMetaData: [ScreenshotAndMetadata?] = []
        
        /// Log
        DDLogInfo("Localization Screenshot Test Runner launched with output directory: \"MFENV_SCREENSHOT_OUTPUT_DIR\": \(outputDir)")
        
        /// Debug
        DDLogInfo("Runner envvars: \(ProcessInfo.processInfo.environment)")
        DDLogInfo("Runner argvars: \(ProcessInfo.processInfo.arguments)")
        
        /// Launch helper
        ///     We should launch the helper first, and not let the app enable it, so we can control its launchArguments.
        let helperApp = sharedf_launch_app(
            url: sharedf_helper_url(),
            args: [
                localized_string_annotation_activation_argument_for_screenshotted_app,
                "-AppleLanguages", "(\(args.locale))",
                "-AppleTextDirection", sharedf_is_rtl_locale(args.locale) ? "YES" : "NO"
            ],
            env: [:],
            kill_app: true
        )
       
        /// Launch mainApp
        let mainApp = sharedf_launch_app(
            url: sharedf_mainapp_url(),
            args: [
                localized_string_annotation_activation_argument_for_screenshotted_app,
                "-AppleLanguages", "(\(args.locale))",
                "-AppleTextDirection", sharedf_is_rtl_locale(args.locale) ? "YES" : "NO"
            ],
            env: [:],
            kill_app: true
        )
       
        /// Validate
        ///     NOTE: This has an exact copy inside `func testTakeScreenshots_Documentation` [Dec 2025]
        assert(helperApp.state != .notRunning && mainApp.state != .notRunning, "One of the apps is not running. It probably crashed. This can currently happen if the Helper doesn't have accessibility permissions [Dec 2025, macOS 26.2 Tahoe]. helperApp.state: \(XCUIApplicationState_ToString(helperApp.state)), mainApp.state: \(XCUIApplicationState_ToString(mainApp.state))")
        
        ///
        /// Helper
        ///
        
        /// Take helper screenshots
        app = helperApp
        XCTContext.runActivity(named: "Take Helper Screenshots") { activity in
            screenshotsAndMetaData.append(contentsOf: testTakeScreenshots_Localization_NavigateHelperAppAndTakeScreenshots(outputDir))
        }
        
        ///
        /// Main App
        ///
        
        /// Take mainApp screenshots
        app = mainApp
        XCTContext.runActivity(named: "Take MainApp Screenshots") { activity in
            let newScreenshotsAndMetaData = testTakeScreenshots_Localization_NavigateAppAndTakeScreenshots(outputDir)
            screenshotsAndMetaData.append(contentsOf: newScreenshotsAndMetaData)
        }
        /// Validate with mainApp
        XCTContext.runActivity(named: "Validate Completeness") { activity in
            /// We only validate toasts. if we add a new screen or other UI to the app that should be screenshotted, we don't have a way to detect that here.
            let didShowAllToastsAndSheets = (MFMessagePort.sendMessage("didShowAllToastsAndSheets", withPayload: nil, toRemotePort: kMFBundleIDApp, waitForReply: true) as! NSNumber).boolValue
            if (!didShowAllToastsAndSheets) {
                XCTFail("The app says we missed screenshotting some toast notifications.")
            }
        }
        
        ///
        /// Write results
        ///
        
        XCTContext.runActivity(named: "Write results") { activity in
            testTakeScreenshots_Localization_writeResults(screenshotsAndMetaData, outputDir)
        }
        
        ///
        /// Unhide other apps
        ///
        sharedf_unhide_other_apps()
    }
    
    // --------------------------
    // MARK: Helper Screenshots
    // --------------------------
    
    fileprivate func testTakeScreenshots_Localization_NavigateHelperAppAndTakeScreenshots( _ outputDirectory: URL) -> [ScreenshotAndMetadata?] {
        
        /// Declare result
        var result = [ScreenshotAndMetadata?]()
        
        /// Get menuBarItem
        let statusItem = app!.statusItems.firstMatch
        
        if (!statusItem.exists) {
            XCTFail("Couldn't get the the menuBarItem. Make sure to switch on 'Show in MenuBar' before running the test")
        }
        
        /// Take screenshot
        statusItem.click()
        let menu = statusItem.menus.firstMatch
        assert(menu.exists)
        let screenshot = takeLocalizationScreenshot(of: menu, name: "Status Item Menu")
        XCTAssert(screenshot != nil, "Could not take screenshots with any localization data for Status Bar Item. Perhaps, the Helper App was started without the localizedString annotation argument? (If so, close the helper and let this test-runner start it)") /// This comment is outdated now since the test-runner will always kill the helper and start its own instance – see `sharedf_launch_app`[Oct 2025]
        result.append(screenshot)
        
        /// Cleanup
        hitEscape()
        
        /// Return
        return result
    }
    
    // --------------------------
    // MARK: Main App Screenshots
    // --------------------------
    
    fileprivate func testTakeScreenshots_Localization_NavigateAppAndTakeScreenshots( _ outputDirectory: URL) -> [ScreenshotAndMetadata?] {
        
        /// Declare result
        var result = [ScreenshotAndMetadata?]()
        
        /// Find navigation elements
        let (screen, window, toolbarButtons, menuBar) = sharedf_find_elements_for_navigating_main_app()
        
        /// Position the window
        sharedf_position_main_app_window(screen, window)
        
        /// Hide embarassing stuff
        window.click() /// Bring to front so Command-Option-H shortcut simulated by `sharedf_hide_other_apps()` works. [Dec 2025]
        sharedf_hide_other_apps()
        
        /// Validate that the app is enabled
        sharedf_validate_that_main_app_is_enabled(window, toolbarButtons)
        
        /// Screenshot GeneralTab
        
        do {
            /// Switch to general tab
            toolbarButtons["general"].click()
            coolWait() /// Need to wait so that the test runner properly waits for the animation to finish
            
            /// Enable updates
            ///     (So that the beta section is expanded)
            let updatesToggle = window.checkBoxes["axCheckForUpdatesToggle"].firstMatch
            if (updatesToggle.value as! Int) != 1 {
                updatesToggle.click()
                coolWait()
            }
            
            /// Take screenshot of fully expanded general tab
            result.append(takeLocalizationScreenshot(of: window, name: "GeneralTab"))

            /// Screenshot toasts
            result.append(contentsOf: sharedf_take_toast_screenshots("general", "GeneralTab Toast %d"))
        }
        
       /// Screenshot ButtonsTab
        
        do {
            toolbarButtons["buttons"].click()
            coolWait()
            
            /// Dismiss restoreDefaultsPopover, in case it pops up.
            hitEscape()
            coolWait()
            
            /// Screenshot Main UI
            do {
                /// Screenshot states
                let restoreDefaultsButton = window.buttons["axButtonsRestoreDefaultsButton"].firstMatch
                assert(restoreDefaultsButton.exists)
                restoreDefaultsButton.click()
                let restoreDefaultsSheet = window.sheets.firstMatch
                let restoreDefaultsRadioButtons = restoreDefaultsSheet.radioButtons.allElementsBoundByIndex
                for (i, radioButton) in restoreDefaultsSheet.radioButtons.allElementsBoundByIndex.reversed().enumerated() { /// Reversed for debugging
                    radioButton.click()
                    hitReturn()
                    hitEscape() /// Close any toasts
                    result.append(takeLocalizationScreenshot(of: window, name: "ButtonsTab State \(i)"))
                    restoreDefaultsButton.click() /// Open the sheet back up
                }
                
                /// Go to default state
                ///     (Default settings for 5+ buttons)
                let defaultRadioButton = restoreDefaultsSheet.radioButtons["axRestoreButtons5"]
                assert(defaultRadioButton.exists)
                defaultRadioButton.click()
                hitReturn()
                hitEscape()
                
                /// Screenshot menus
                ///     (Which let you pick the action in the remaps table)
                for (i, popupButton) in window.popUpButtons.allElementsBoundByIndex.enumerated() {
                    
                    /// Click
                    popupButton.click()
                    let menu = popupButton.menus.firstMatch
                    
                    /// Screenshot
                    result.append(takeLocalizationScreenshot(of: menu, name: "ButtonsTab Menu \(i)"))
                    
                    /// Option screenshot
                    XCUIElement.perform(withKeyModifiers: .option) {
                        result.append(takeLocalizationScreenshot(of: menu, name: "ButtonsTab Menu \(i) (Option)"))
                    }
                    
                    /// Clean up
                    hitEscape()
                }
            }
            
            /// Screenshots ButtonsTab toasts
            result.append(contentsOf: sharedf_take_toast_screenshots("buttons", "ButtonsTab Toast %d"))
            
            /// Screenshot buttonsTab sheets
            ///     (The ones invoked by the two buttons in the bottom left and bottom right)
            for (i, button) in window.buttons.matching(NSPredicate(format: "identifier IN %@", ["axButtonsOptionsButton", "axButtonsRestoreDefaultsButton"])).allElementsBoundByIndex.enumerated() {
                
                /// Click
                button.click()
                coolWait() /// Not necessary. Sheets have a native animation where XCUITest automatically correctly
                
                /// Get sheet
                let sheet = window.sheets.firstMatch
                
                /// Screenshot
                result.append(takeLocalizationScreenshot(of: sheet, name: "ButtonsTab Sheet \(i)"))
                
                /// Cleanup
                hitEscape()
            }
        }
        
        /// Screenshot menubar
        
        do {
            /// Screenshot menuBar itself
            result.append(takeLocalizationScreenshot(of: menuBar, name: "MenuBar"))
            
            /// Screenshot each menuBarItem
            var didClickMenuBar = false
            for (i, menuBarItem) in menuBar.menuBarItems.allElementsBoundByIndex.enumerated() {
                
                /// Skip Apple menu
                if i == 0 { continue }
                
                /// Reveal menu
                if !didClickMenuBar {
                    menuBarItem.click()
                    didClickMenuBar = true
                } else {
                    menuBarItem.hover()
                }
                let menu = menuBarItem.menus.firstMatch
                
                /// Take screenshot of menu
                result.append(takeLocalizationScreenshot(of: menu, name: "MenuBar Menu \(i)"))
                
                /// Take screenshot with option held (reveal secret/alternative menuItems)
                XCUIElement.perform(withKeyModifiers: .option) {
                    result.append(takeLocalizationScreenshot(of: menu, name: "MenuBar Menu \(i) (Option)"))
                }
            }
            
            /// Dismiss menu
            if didClickMenuBar {
                hitEscape()
            }
        }
        
        /// Screenshot special views only accessible through the menuBar
        
        do {
            /// Find "activate" license menu item
            let macMouseFixMenuItem = menuBar.menuBarItems.allElementsBoundByIndex[1]
            macMouseFixMenuItem.click()
            let macMouseFixMenu = macMouseFixMenuItem.menus.firstMatch
            let activateLicenseItem = macMouseFixMenu.menuItems["axMenuItemActivateLicense"].firstMatch
            
            /// Click
            activateLicenseItem.click()
            
            /// Delete license key
            /// Delete license key from the textfield, so it's hidden in the screenshot, and the placeholder appears instead
            app?.typeKey(.delete, modifierFlags: [])
            
            /// Find sheet
            var sheet = window.sheets.firstMatch
            
            /// Sheenshot
            result.append(takeLocalizationScreenshot(of: sheet, name: "ActivateLicenseSheet"))
            
            /// Screenshot toasts
            result.append(contentsOf: sharedf_take_toast_screenshots("licensesheet", "ActivateLicenseSheet Toast %d"))
            
            /// Cleanup licenseSheet
            hitEscape()
        }
        
        /// Screenshot AboutTab
        
        do {
            toolbarButtons["about"].click()
            coolWait()
            result.append(takeLocalizationScreenshot(of: window, name: "AboutTab"))
            
            /// Screenshot alert
            
            /// Click
            window.staticTexts["axAboutSendEmailButton"].firstMatch.click()
            
            /// Get sheet
            var sheet = window.sheets.firstMatch
            
            /// Screenshot
            result.append(takeLocalizationScreenshot(of: sheet, name: "AboutTab Email Alert"))
            
            /// Cleanup
            hitEscape()
        }
        
        
        /// Screenshot ScrollingTab
        
        do {
            toolbarButtons["scrolling"].click()
            coolWait()
            
            /// Initialize state of tab
            let restoreDefaultModsButton = window.buttons["axScrollingRestoreDefaultModifiersButton"].firstMatch
            if restoreDefaultModsButton.exists {
                restoreDefaultModsButton.click()
            }
            
            /// Screenshot states
            for (i, popUpButton) in window.popUpButtons.allElementsBoundByIndex.enumerated() {
                
                /// Gather menu items
                popUpButton.click()
                let menuItems = popUpButton.menuItems.allElementsBoundByIndex.enumerated()
                hitEscape()
                
                for (j, menuItem) in menuItems {
                    
                    /// Click popUpButton
                    popUpButton.click()
                    if (!menuItem.isHittable || !menuItem.isEnabled) {
                        hitEscape()
                        continue
                    }
                    
                    /// Click menu item
                    menuItem.click()
                    coolWait()
                    
                    /// Screenshot state of scrolling tab
                    result.append(takeLocalizationScreenshot(of: window, name: "ScrollingTab State \(i)-\(j)"))
                }
            }
            
            /// Screenshot scrollingTab menus
            for (i, popUpButton) in window.popUpButtons.allElementsBoundByIndex.enumerated() {
                
                /// Click popup button
                popUpButton.click()
                let menu = popUpButton.menus.firstMatch
                
                /// Take screenshot
                result.append(takeLocalizationScreenshot(of: menu, name: "ScrollingTab Menu \(i)"))
                XCUIElement.perform(withKeyModifiers: .option) {
                    if ((false)) { /// The menus on the scrolling tab don't have secret options, at least at the time of writing. NOTE: Update this if you add secret options.
                        result.append(takeLocalizationScreenshot(of: menu, name: "ScrollingTab Menu \(i) (Option)"))
                    }
                }
                
                /// Cleanup
                hitEscape()
            }
            
            /// Screenshots ScrollingTab toasts
            result.append(contentsOf: sharedf_take_toast_screenshots("scrolling", "ScrollingTab Toast %d"))
        }
        
        
        /// Return
        
        return result
    }
    
    // --------------------------
    // MARK: Write results
    // --------------------------
    
    fileprivate func testTakeScreenshots_Localization_writeResults(_ screenshotsAndMetadata: [ScreenshotAndMetadata?], _ outputDirectory: URL) {
        
        /// Write the screenshots and their metadata in the format found inside `.xcloc` localization catalogs [Aug 2025]
        
        /// Convert screenshotsAndMetadata to localizedStringData.plist structure
        var screenshotNameToScreenshotDataMap = [String: Data]()
        var localizedStringData: LocalizedStringData = []
        for scr in screenshotsAndMetadata {
            
            guard let scr = scr else { continue }
            
            var screenshotUsageCount = 0
            
            let screenshot = scr.screenshot
            let screenshotName = scr.metadata.screenshotName
            for fr in scr.metadata.screenshotAnnotations {
                let stringFrame = fr.frame
                for str in fr.localizableStringsInFrame {
                    let localizedString = str.uiString
                    for k in str.stringAnnotations {
                        let stringKey = k.key
                        var stringTable = k.table
                        
                        /// Map empty table to "Localizable"
                        ///     Otherwise the Xcode screenshot viewer breaks.
                        if stringTable == "" { stringTable = "Localizable" }
                        
                        #if false /// No longer necessary to duplicate the screenshots when using our `Xcloc Editor.app` instead of Xcode. [Nov 2025]
                            /// Duplicate screenshot
                            ///     Each stringKey needs its own, unique screenshot file, otherwise the Xcode viewer breaks and shows the same frame for every string key. (Tested under Xcode 15 stable & Xcode 16 Beta)
                            screenshotUsageCount += 1
                            let screenshotName = "\(screenshotUsageCount). Copy - \(screenshotName).jpeg"
                        
                        
                            /// Convert image
                            ///     In the WWDC demos they used jpeg, but .png is a bit higher res I think.
                            guard let bitmap = screenshot.image.representations.first as? NSBitmapImageRep else { fatalError() }
                            let imageData = bitmap.representation(using: .jpeg, properties: [:])
                            
                            /// Store name -> screenshot mapping
                            screenshotNameToScreenshotDataMap[screenshotName] = imageData
                        #else
                            
                            let screenshotName = screenshotName + ".jpeg"
                            
                            if screenshotNameToScreenshotDataMap[screenshotName] == nil {
                                /// Convert image
                                ///     In the WWDC demos they used jpeg, but .png is a bit higher res I think.
                                guard let bitmap = screenshot.image.representations.first as? NSBitmapImageRep else { fatalError() }
                                let imageData = bitmap.representation(using: .jpeg, properties: [:])
                                
                                /// Store name -> screenshot mapping
                                screenshotNameToScreenshotDataMap[screenshotName] = imageData
                            }
                        
                        #endif
                        
                        /// Store the encodable data (everything except the screenshot itself) to the localizedStringData datastructure
                        var didAttachToExistingDatum = false
                        let newScreenshotData = LocalizedStringDatum.Screenshot(name: screenshotName, frame: NSStringFromRect(stringFrame))
                        for (i, var existingDatum) in localizedStringData.enumerated() {
                            if existingDatum.stringKey == stringKey && existingDatum.tableName == stringTable {
                                existingDatum.screenshots.append(newScreenshotData)
                                localizedStringData[i] = existingDatum /// Need to directly assign to index due to Swift value types
                                assert(!didAttachToExistingDatum)
                                didAttachToExistingDatum = true
                            }
                        }
                        if !didAttachToExistingDatum {
                            let newDatum = LocalizedStringDatum(stringKey: stringKey, screenshots: [newScreenshotData], tableName: stringTable, bundlePath: "some/path", bundleID: "some.id")
                            localizedStringData.append(newDatum)
                        }
                    }
                }
            }
        }
        
        /// Create the output directory
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: outputDirectory.path()) {
            do {
                try fileManager.createDirectory(atPath: outputDirectory.path(), withIntermediateDirectories: true, attributes: nil)
                DDLogInfo("Output directory created: \(outputDirectory)")
            } catch {
                XCTFail("Error creating output directory: \((error as NSError).code) : \((error as NSError).domain)") /// This is a weird attempt at getting a non-localized description of the string
                return
            }
        }
        
        /// Write metadata to file
        do {
            let plistFileName = xcode_screenshot_taker_outputted_metadata_filename
            let plistFilePath = (outputDirectory.path() as NSString).appendingPathComponent(plistFileName)
            let plistData = try PropertyListEncoder().encode(localizedStringData)
            try plistData.write(to: URL(fileURLWithPath: plistFilePath))
        } catch {
            XCTFail("Error: Failed to write screenshot metadata to file as json: \(error) \((error as NSError).code) : \((error as NSError).domain)")
        }
        
        /// Write screenshots to file
        for (screenshotName, screenshotData) in screenshotNameToScreenshotDataMap {
            let filePath = (outputDirectory.path() as NSString).appendingPathComponent(screenshotName)
            do {
                try screenshotData.write(to: URL(fileURLWithPath: filePath))
            } catch {
                XCTFail("Error: Failed to screenshot to file: \((error as NSError).code) : \((error as NSError).domain)")
            }
        }
        
        /// Log
        DDLogInfo("Wrote result to output directory \(outputDirectory.path())")
    }
    
    // --------------------------
    // MARK: Take Screenshot
    // --------------------------
    
    func takeLocalizationScreenshot(of element: XCUIElement, name screenshotBaseName: String) -> ScreenshotAndMetadata? {
        var result: ScreenshotAndMetadata? = nil
        do {
            result = try _takeLocalizationScreenshot(of: element, name: screenshotBaseName)
        } catch {
            DDLogInfo("Taking Localization screenshot threw error: \(error)")
        }
        return result
    }
    
    func _takeLocalizationScreenshot(of topLevelElement: XCUIElement, name screenshotBaseName: String) throws -> ScreenshotAndMetadata? {
        
        /// Windows and the menuBar are examples of topLevelElements
        ///     If we screenshot them separately we can screenshot all the UI our app is displaying without screenshotting the whole screen.
        
        /// Take screenshot
        let screenshot = topLevelElement.screenshot() /// [Jan 1 2025] Just saw this fail randomly with error:      > /Users/noah/mmf-stuff/mac-mouse-fix/LocalizationScreenshotTaker/LocalizationScreenshots.swift:1381: error: -[Localization_Screenshot_Taker.LocalizationScreenshotClass testTakeScreenshots_Localization] : Element Window cannot request screenshot data because it does not exist
        
        /// Get screenshot frame
        var screenshotFrame = topLevelElement.screenshotFrame()
        
        /// Validate screenshot frame
        let displayBounds: CGRect = CGDisplayBounds(topLevelElement.screen().displayID()); /// Not sure if we should be flipping the coords
        let screenshotFrameOnScreenArea = screenshotFrame.intersection(displayBounds)
        if !screenshotFrame.equalTo(screenshotFrameOnScreenArea)  {
            if ((false)) { /// This check makes sense for menus inside the window, but for the menuBar menus this invevitably fails.
                XCTFail("Error: Screenshot would be cut off by the edge of the screen. Move the window to the center of the screen to prevent this.")
            } else {
                screenshotFrame = screenshotFrameOnScreenArea
            }
        }
        
        /// Get snapshot of ax hierarchy of topLevelElement
        let snapshot: XCUIElementSnapshot?
        do {
            snapshot = try topLevelElement.snapshot()
        } catch {
            snapshot = nil
        }
        
        /// Convert ax hierarchy to tree
        let tree = TreeNode<XCUIElementSnapshot>.tree(withKVCObject: snapshot!, childrenKey: "children")
        
        /// TEST
//        let treeDescription = tree.description()
//        DDLogInfo("The tree: \(treeDescription)")
        
        /// Debug helper
        var logContinueReason = { (reason: String) in print("_takeLocalizationScreenshot: Continuing because: \(reason)") }
        
        /// Find localizedStings
        ///     & their metadata
        var framesAndStringsAndKeys: [ScreenshotAndMetadata.Metadata.Frame] = []
        for nodeAsAny in tree.depthFirstEnumerator() {
            
            /// Unpack node
            let node = nodeAsAny as! TreeNode<XCUIElementSnapshot>
            let nodeSnapshot: XCUIElementSnapshot = node.representedObject!
            
            /// Get the underlying AXUIElement
            ///     (since its strings dont have 512 character limit we see in the nodeSnapshot.dictionaryRepresentation())
            ///     (We made a bunch of other decisions based on the 512 character limit, such as using space-efficient quaternaryEncoding for the secretMessages, now the limit doesn't exist anymore.)
            let axuiElement: AXUIElement = getAXUIElementForXCElementSnapshot(nodeSnapshot)!.takeUnretainedValue()
            
            /// Debug log
            DDLogDebug("_takeLocalizationScreenshot: Parsing AXUIElement: \(AXUIElement_Description(axuiElement))")
            
            /// Get all attr names
            var attrNames: CFArray?
            let err: AXError = AXUIElementCopyAttributeNames(axuiElement, &attrNames)
            if err != .success { fatalError("AXUIElementCopyAttributeNames failed with error \(err). (This seems to just randomly happen. Try restarting the script [Dec 2026])") }
            
            /// Iterate attr names and get their values + any secret messages
            var stringsAndSecretMessages: [String: [FoundSecretMessage]] = [:]
            for attrName in (attrNames! as NSArray) {
                
                /// Get axAttr value
                var attrValue: CFTypeRef?
                AXUIElementCopyAttributeValue(axuiElement, (attrName as! CFString), &attrValue)
                
                /// Check: Is it a string?
                guard let string = attrValue as? String else {
                    if (false) { logContinueReason("(Attribute \"\(attrName)\") Not a string"); }
                    continue
                }
                
                /// Extract any secret messages
                let secretMessages = string._secretMessages() as! [FoundSecretMessage] /// TODO: Why use this in addition to extractAnnotations: ?? [Dec 2025]
                
                /// Skip if no secret messages
                if secretMessages.count == 0 {
                    logContinueReason("(Attribute \"\(attrName)\") 0 secret messages");
                    continue
                }
                
                /// Store secret mesages
                print("_takeLocalizationScreenshot: Appending to result: (Attribute \"\(attrName)\")\n\(secretMessages)");
                stringsAndSecretMessages[string] = secretMessages
            }
            
            /// Skip
            ///     If this node doesn't have secretMessages
            if stringsAndSecretMessages.count == 0 {
                logContinueReason("0 secret messages on this AX Element.");
                continue
            }
            
            /// Extract localization key+table from each secret message
            var localizedStrings = [ScreenshotAndMetadata.Metadata.Frame.String_]()
            
            for (string, secretMessages) in stringsAndSecretMessages {
            
                var localizationKeys = [ScreenshotAndMetadata.Metadata.Frame.String_.XCStringsData]()
            
                if let annotations: [StringAnnotation] = LocalizedStringAnnotation.extractAnnotations(from: string) {
                    for annotation in annotations {
                        localizationKeys.append(.init(key: annotation.key, table: annotation.table, uiString: (string as NSString).substring(with: annotation.rangeInString)))
                    }
                }
                
                /// Append to result
                if localizationKeys.count > 0 {
                    let new = ScreenshotAndMetadata.Metadata.Frame.String_(uiString: string, stringAnnotations: localizationKeys);
                    print("_takeLocalizationScreenshot: Appending to result:\(new)");
                    localizedStrings.append(new)
                }
            }
            
            /// Guard: No localizedStrings for this node
            guard !localizedStrings.isEmpty else {
                logContinueReason("No localized strings for this AX Element.");
                continue
            }
            
            /// Get frame for this node
            var frame = nodeSnapshot.frame
            guard frame != .zero else {
                assert(false)
                continue
            }
            
            /// Guard: hitTest
            ///     This slows down the screenshot-taking noticably, so we're trying to do this as late as possible (after all the other filters)
            ///     What we really want to know is whether the element will be visible in our screenshots, but hit-testing like this is the closest I can find.
            /// Discussion:
            ///     We call `AXUIElementCopyElementAtPosition()` with the hitPoint that the element represented by `node` reports to have, and see if it returns a different element. If so, we assume that the element is
            ///     invisible or covered up by another element.
            ///     This successfully filters out alternate NSMenuItems, collapsed and swapped out stackViews (See Collapse.swift), and perhaps more.
            ///     I'm not sure if there are any false positives. Update: There don't seem to be.
            /// Alternatives:
            ///     The core of this is `AXUIElementCopyElementAtPosition()`, which is a little slow.
            ///     We also tried to use `XCUIHitPointResult.isHittable()` but that still returns true for the hidden/obscured elements we want to filter out.
            ///     We also tried to use the private `-[XCElementSnapshot hitTest]:`, but I think I couldn't figure out how to use it correctly, before we found the `AXUIElementCopyElementAtPosition()` approach.
            var hittedAXUIElement: AXUIElement? = nil
            var idk: AnyObject? = nil
            let hitPoint: XCUIHitPointResult = hitPointForSnapshot_ForSwift(nodeSnapshot, &idk)!
            assert(idk == nil)
            let rawHitPoint: NSPoint = hitPoint.hitPoint()
            AXUIElementCopyElementAtPosition(appAXUIElement!, Float(rawHitPoint.x), Float(rawHitPoint.y), &hittedAXUIElement) /// This is a little slow
            if let hittedAXUIElement = hittedAXUIElement, hittedAXUIElement == axuiElement { }
            else {
                if !alreadyLoggedHitTestFailers.contains(axuiElement) {
                    print("_takeLocalizationScreenshot: HitTest Failed: Skipping annotation of element: \(nodeSnapshot) || Skipped keys: \(localizedStrings.flatMap { s in s.stringAnnotations.map { k in k.key } })") /// If hitTest fails, the element is probably invisible or covered by another element.
                    alreadyLoggedHitTestFailers.append(axuiElement) /// We want to log all the elements that are filtered out due to failed hitTests - to check if there are any false positives. (Check if we still end up with correct annotations for those hitTestFailers in the resulting .xcloc file)
                }
                logContinueReason("AX Element not hittable.");
                continue
            }
            
            /// Convert coordinate system of frame from screen coords to screenshot coords
            frame = sharedf_snapshot_frame_to_screenshot_frame(frame, screenshot_frame_in_screen: screenshotFrame)
            
            /// Append to result
            
            framesAndStringsAndKeys.append(ScreenshotAndMetadata.Metadata.Frame(frame: frame, localizableStringsInFrame: localizedStrings))
        }
        
        /// Filter out invalid frames
        ///     - Hidden (zero-height) menu items show up with height 2 - want to filter them out
        ///     - Update: The hitTest already filters the zero-height elements out, so this is unnecessary now.
        let groupedFrames = Dictionary(grouping: framesAndStringsAndKeys) { frameAndStringAndKey in
            let isValidFrame = frameAndStringAndKey.frame.width >= 5 && frameAndStringAndKey.frame.height >= 5
            return isValidFrame
        }
        let validFramesAndStringsAndKeys = groupedFrames[true]
        
        /// Validate
        let invalidFramesAndStringsAndKeys = groupedFrames[false]
        if (invalidFramesAndStringsAndKeys != nil) {
            assert(topLevelElement.elementType == XCUIElement.ElementType.menuBar ||
                   topLevelElement.elementType == XCUIElement.ElementType.menu)
        }
        
        /// Store result
        if let f = validFramesAndStringsAndKeys {
            let thisResult = ScreenshotAndMetadata(screenshot: screenshot,
                                                   metadata: ScreenshotAndMetadata.Metadata(screenshotName: screenshotBaseName,
                                                                                            screenshotFrame: screenshotFrame,
                                                                                            snapshotTree: tree,
                                                                                            screenshotAnnotations: f))
            return thisResult
        } else {
            DDLogDebug("""
            _takeLocalizationScreenshot: 
            Returning nil.
            framesAndStringsAndKeys: \(framesAndStringsAndKeys);
            groupedFrames: \(groupedFrames);
            """);
            return nil
        }
    }
    
    // --------------------------
    // MARK: Helper
    // --------------------------
    
    func hitEscape() {
        app?.typeKey(.escape, modifierFlags: [])
    }
    func hitReturn() {
        app?.typeKey(.return, modifierFlags: [])
    }
    func coolWait() {
        usleep(useconds_t(Double(USEC_PER_SEC) * 0.5))
        app?._waitForQuiescence()
    }
}

func ScreenshotAndMetadata_description_from_key_value_pairs(_ pairs: [(String, CustomStringConvertible)]) -> String {
    
    /// [Aug 2025] Helper for printing `struct ScreenshotAndMetadata`, because default swift description is extremely verbose
    ///     Have to define this far away, at file scope, cause of weird Swift compiler errors
    
    func addIndent(_ s: String) -> String { return s.replacingOccurrences(of: "(^|\n)(.)", with: "$1    $2", options: [.regularExpression]) } /// [Aug 2025] We have multiple implementations for indenting strings across the codebase but they didn't work properly here for some reason. (Tried `.string(byAddingIndent: 4, withCharacter: " ")`)
    
    var result = "{"
    
    for (i, (k, v)) in pairs.enumerated() {
        result += "\n    "
        
        let vDesc: String
        
        if let v = v as? Swift.Array<CustomStringConvertible> {
            let descs = v.map { x in x.description }
            let descsHaveNoLinebreaks = descs.allSatisfy({ desc in !desc.contains("\n") })
            if descsHaveNoLinebreaks    { vDesc = "[\(descs.joined(separator: ", "))]" }
            else                        { vDesc = "[\n\(addIndent(descs.joined(separator: ",\n")))\n]" }
        }
        else { vDesc = v.description; }
                    
        if vDesc.contains("\n") {
            result += "\(k):\n\(addIndent(vDesc))"
        } else {
            result += "\(k): \(vDesc)"
        }
    }
    
    result += "\n}"
    
    return result
}

func currentFilePath(_path: NSString = #file) -> NSString {
    return _path
}
