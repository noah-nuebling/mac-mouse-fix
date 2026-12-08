//
// --------------------------------------------------------------------------
// AboutTabController.swift
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2022
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

import Cocoa

class AboutTabController: NSViewController {

//    var isLicensed = ConfigValue<Bool>(configPath: "License.isLicensedCache")
    
    /// Outlets and vars
    
    @IBOutlet weak var versionField: NSTextField!
    
    @IBOutlet weak var moneyCell: NSView!
    @IBOutlet weak var moneyCellLink: Hyperlink!
    @IBOutlet weak var moneyCellImage: NSImageView!
    
    var trialSectionManager: TrialSectionManager?
    @IBOutlet weak var trialCell: TrialSection! /// TODO: Rename to trialSection
    @IBOutlet weak var trialSectionContainer: NSView!
    
    var payButtonWrapper: NSView? = nil
    var payButtonwrapperConstraints: [NSLayoutConstraint] = []
    
    var currentIsLicensed: Bool? = nil
    var currentLicenseConfig: MFLicenseConfig? = nil
    var currentLicenseState: MFLicenseState? = nil
    var currentTrialState: MFTrialState? = nil

    private var trackingArea: NSTrackingArea? = nil
    
    /// Outlets for constraints we need to adjust/replace for RTL languages (Added for Arabic (ar) [Dec 2026])
    ///     - These look like `"<linkCell.leading == 0.25 * linkRow.centerX>"`
    ///     - The `0.25` on the `centerX` isn't flipped properly by AppKit for RTL, so we need to do it manually.
    ///     -  Every `linkRow` has 4 of these constraints: [Dec 2026]
    ///         `Col1`: `leftLinkCell.leading   == 0.250 * linkRow.centerX`
    ///         `Col2`: `leftLinkCell.trailing  == 1.000 * linkRow.centerX`
    ///         `Col3`: `rightLinkCell.leading  == 1.125 * linkRow.centerX`
    ///         `Col4`: `rightLinkCell.trailing == 1.750 * linkRow.centerX`
    ///     - Solution: For RTL languages, we mirror the multipliers of these constraints around 1.000 on the number line [Dec 2026]
    @IBOutlet var LTRCenterXConstraint_Row1_Col1: NSLayoutConstraint!
    @IBOutlet var LTRCenterXConstraint_Row1_Col2: NSLayoutConstraint!
    @IBOutlet var LTRCenterXConstraint_Row1_Col3: NSLayoutConstraint!
    @IBOutlet var LTRCenterXConstraint_Row1_Col4: NSLayoutConstraint!
    
    @IBOutlet var LTRCenterXConstraint_Row2_Col1: NSLayoutConstraint!
    @IBOutlet var LTRCenterXConstraint_Row2_Col2: NSLayoutConstraint!
    @IBOutlet var LTRCenterXConstraint_Row2_Col3: NSLayoutConstraint!
    @IBOutlet var LTRCenterXConstraint_Row2_Col4: NSLayoutConstraint!
    
    @IBOutlet var LTRCenterXConstraint_Row3_Col1: NSLayoutConstraint!
    @IBOutlet var LTRCenterXConstraint_Row3_Col2: NSLayoutConstraint!
    @IBOutlet var LTRCenterXConstraint_Row3_Col3: NSLayoutConstraint!
    @IBOutlet var LTRCenterXConstraint_Row3_Col4: NSLayoutConstraint!
    
    @IBOutlet var LTRCenterXConstraint_Row4_Col1: NSLayoutConstraint!
    @IBOutlet var LTRCenterXConstraint_Row4_Col2: NSLayoutConstraint!
    @IBOutlet var LTRCenterXConstraint_Row4_Col3: NSLayoutConstraint!
    @IBOutlet var LTRCenterXConstraint_Row4_Col4: NSLayoutConstraint!
    
    
    /// IBActions
    @IBAction func sendEmail(_ sender: Any) {
        
        /// Create alert
        
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = MFLocalizedString("mail-alert.title", comment: "")
        alert.informativeText = MFLocalizedString("mail-alert.body", comment: "")
        //alert.showsSuppressionButton = true
        let sendButton = alert.addButton(withTitle: MFLocalizedString("mail-alert.send", comment: ""))
        let backButton = alert.addButton(withTitle: MFLocalizedString("mail-alert.back", comment: ""))
        sendButton.keyEquivalent = IBUtility.keyChar(forLiteral: "return")!
        backButton.keyEquivalent = IBUtility.keyChar(forLiteral: "escape")!
        
        /// Set mail icon
        
        if let mailURL = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "mailto:noah.n.public@gmail.com")!) {
            
            let mailPath: String
            if #available(macOS 13.0, *) {
                mailPath = mailURL.path(percentEncoded: false)
            } else {
                mailPath = mailURL.path
            }
            let mailIcon = NSWorkspace.shared.icon(forFile: mailPath)
            
            alert.icon = mailIcon
        }
        
        /// Display alert
        guard let window = MainAppState.shared.window else { return }
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(string: "mailto:noah.n.public@gmail.com")!)
            }
        }
    }
    
    /// Init
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        /// Store self in MainAppState for global access
        MainAppState.shared.aboutTabController = self
        
        // TODO: Links to Acknowledgements, Readme and Website should probably be localized.
        
        /// Set up versionField
        /// Notes:
        ///  - Explanation for `let versionFormatExists =` logic: If the key doesn't exist in Localizable.strings, then `MFLocalizedStringgg()` returns the key. But bartycrouch (I think) automatically creates the key and initializes it to emptyString.
        ///     (Note: Don't use MFLocalizedStringggg real name in comments or BartyCrouch gets confused.)
        ///  - We're handling the case that the `app-version` key doesn't exist here, because we're adding the version-format stuff right before the 3.0.0 release, and the Korean and Chinese translations don't contain the 'app-version' key, yet.
        
        let versionFormat = MFLocalizedString("app-version", comment: "Note: %@ will be the app version, e.g. '3.0.0 (22027)'")
        let versionFormatExists = versionFormat.count != 0 && versionFormat != "app-version"
        let versionNumbers = "\(Locator.bundleVersionShort()) (\(Locator.bundleVersion()))"
        versionField.stringValue = versionFormatExists ? String(format: versionFormat, versionNumbers) : versionNumbers
        
        /// Init trialSectionManager
        ///     The manager swaps out the trialSection and stuff, so always access the trialSection through the manager!
        trialSectionManager = TrialSectionManager(trialCell)
        
        /// Lower-bound trialSection width
        ///     [Jul 2025] This is a bit of a hack. This currently prevents the freeCountry message from being cut-off in Chinese (in which the AboutTab is very narrow.)
        ///     If we set a constraint preventing the trialSection from being clipped directly, that will jankily change the AboutTab width as the AboutTab opens the first time. Not sure why.  Hardcoding a minimum width seems to fix this just fine.
        ///     Of the 3 Chinese variants MMF supports, "(Simplified)" is the worst and is what this lower bound is based on.
        trialSectionContainer.widthAnchor.constraint(greaterThanOrEqualToConstant: 400.0).isActive = true
        
        /// Get licensing info
        ///     Notes:
        ///     - Not using the completionHandler of `Licensing.licensingState` here since it's asynchronous. However, calling `licensingState()` will update isLicensed and then the UI will update. We could also have separated ConfigValue for the daysOfUse config value, but I don't think it'll be noticable if that doesn't update totally correctl
        ///         - Update: Oct 2024: This is totally outdated and I don't know what it means anymore.
        
        do {
            /// Get cache
            let (cachedLicenseConfig, cachedLicenseState, cachedTrialState) = License.checkLicenseAndTrial_Preliminary()
            
            /// Step 1: Set UI to cache
            if cachedLicenseState.isLicensed {
                updateUI_WithIsLicensedTrue(licenseState: cachedLicenseState) /// Don't dispatch to main here bc this should already be running on main (?)
            } else {
                updateUI_WithIsLicensedFalse(licenseConfig: cachedLicenseConfig, trialState: cachedTrialState)
            }
            
            /// 2. Get real values and update UI again
            //updateUIToCurrentLicense()
        }
        
        /// Flip constraints for RTL languages (Arabic/ar) (See where the `LTRCenterXConstraint_...` constants are declared for more info) [Dec 2026]
        if self.view.userInterfaceLayoutDirection == .rightToLeft {
            for c in [
                LTRCenterXConstraint_Row1_Col1,
                LTRCenterXConstraint_Row1_Col2,
                LTRCenterXConstraint_Row1_Col3,
                LTRCenterXConstraint_Row1_Col4,
                
                LTRCenterXConstraint_Row2_Col1,
                LTRCenterXConstraint_Row2_Col2,
                LTRCenterXConstraint_Row2_Col3,
                LTRCenterXConstraint_Row2_Col4,
                
                LTRCenterXConstraint_Row3_Col1,
                LTRCenterXConstraint_Row3_Col2,
                LTRCenterXConstraint_Row3_Col3,
                LTRCenterXConstraint_Row3_Col4,
                
                LTRCenterXConstraint_Row4_Col1,
                LTRCenterXConstraint_Row4_Col2,
                LTRCenterXConstraint_Row4_Col3,
                LTRCenterXConstraint_Row4_Col4
            ] {
                
                /// No clue why you have to do this
                guard let c else { fatalError() }
                
                /// Validate
                assert(c.constant == 0) /// Otherwise this would also need mirroring [Dec 2026]
                
                /// Copy `c` with new mirrored multiplier that will work for RTL
                let d = NSLayoutConstraint(
                    item:       c.firstItem as Any,
                    attribute:  c.firstAttribute,
                    relatedBy:  c.relation,
                    toItem:     c.secondItem,
                    attribute:  c.secondAttribute,
                    multiplier: 2 - c.multiplier, /// Mirror the multiplier along the 1.00 point on the number line. See explanations above [Dec 2026]
                    constant:   0)
                
                /// Copy stuff that's not part of the constraint initializer
                d.priority = c.priority;
                d.identifier = c.identifier;
                
                /// Deactivate `c`
                c.isActive = false; /// These are retained by our strong outlets which is unnecessary but doesn't matter [Dec 2026]
                
                /// Activate `d`
                d.isActive = true; /// These are now retained by the view-hierarchy [Dec 2026]
            }
        }
    }
    
    /// Did appear
    
    override func viewDidAppear() {
        /// Step 2: Get real values and update UI
        ///     Notes:
        ///         - Why are we doing step 2 in viewDidAppear() and step 1 in viewDidLoad()?
        ///         - viewDidAppear() is called twice upon app launch for some reason (Oct 2024)
        ///             Testing: [Jan 2025] seems like the two calls are a few hundred ms apart, so debouncing is prolly not the best choice?
        
        updateUIToCurrentLicense()
    }
    
    /// Update UI
    
    func updateUIToCurrentLicense() {
            
        /// This is called on load and when the user activates/deactivates their license.
        /// - It would be cleaner and prettier if we used a reactive architecture where you have some global master license state that all the UI that depends on it subscribes to. Buttt we really only have UI that depends on the license state here on the about tab, so that would be overengineering. On the other hand we need to store the AboutTabController instance in MainAppState for global access if we don't use the reactive architecture which is also a little ugly.
        
        
        /// Start an async context
        /// Notes:
        /// - @MainActor so all licensing code runs on the mainthread.
        Task.init(priority: .userInitiated, operation: { @MainActor in assert(Thread.isMainThread)
            
            let licenseState = await GetLicenseState.get()
                
            if licenseState.isLicensed {
                mfrun(CFRunLoopGetMain()) { self.updateUI_WithIsLicensedTrue(licenseState: licenseState) } /// Dispatch to main bc UI updates need to run on main. Update: [Jun 2025] This is probably unnecessary now that we're running all the License stuff on the main thread anyways.
            } else {
                let licenseConfig = await GetLicenseConfig.get() /// Only get the licenseConfig if the app *is not* licensed - that way, if the app *is* licensed through offline validation, we can avoid all internet connections.
                let trialState = GetTrialState.get(licenseConfig)
                mfrun(CFRunLoopGetMain()) { self.updateUI_WithIsLicensedFalse(licenseConfig: licenseConfig, trialState: trialState) }
            }
        })
    }
    
    func updateUI_WithIsLicensedTrue(licenseState: MFLicenseState) {
        
            /// Also see `updateUI_WithIsLicensedFalse()` - the first few lines are logically identical and should be kept in sync
            
            /// Guard: no change from 'current' values
            ///     This prevents unnecessary rerendering of the UI when this function is called several times with the same arguments. (Which we expect to happen - this function is first supposed to be called with cached LicenseState and then with the real LicenseState from the server - as soon as that's available.)
            let isLicensed = true
            if currentIsLicensed == isLicensed &&
               currentLicenseState == licenseState
            {
                return
            }
            
            /// Update 'current' values
            ///     Note: We don't need to copy the values before we store them into the `current...` variables, because they are immutable
            currentIsLicensed = isLicensed
            currentLicenseState = licenseState
            
            /// Deactivate tracking area
            if let trackingArea = self.trackingArea {
                self.view.removeTrackingArea(trackingArea)
            }
            
            ///
            /// Replace payButton with milkshake link
            ///
            
            /// Note: This only does something if the UI was first updated in the unlicensed state and now it's going back to licensed state. When we hit this straight after loading from IB, the payButtonWrapper will just be nil and the moneyCellLink will be unhidden already, and the moneyCellImage will be the milkshake already, and the trackingArea will be nil (I think?), so this won't do anything.
            
            /// Show link and hide payButton
            self.payButtonWrapper?.isHidden = true
            self.moneyCellLink.isHidden = false
            
            /// Swap shopping bag image for milkshake image
            ///     Not sure if the scaling and symbol config is necessary here?
            
            self.moneyCellImage.imageScaling = .scaleNone
            if #available(macOS 11.0, *) {
                self.moneyCellImage.symbolConfiguration = .init(scale: .large)
            }
            self.moneyCellImage.image = NSImage(named: .init("LittleMilkshakeOutlines"))
            
            ///
            /// Replace trial section with thank you section
            ///
            
            /// Stop managing trial section
            ///     So we can do manual manipulations
            trialSectionManager?.stopManaging()
            
            /// HACK: Turn of clipping
            ///     The fact that this is necessary, means there's something I don't understand.
            ///     Explanation:
            ///         - The clipping is originally turned off via User Defined Runtime Attributes in IB. Then the view is saved, swapped out with animations on mouse hover, and restored by trialSectionManager. We know it's restored at this point because we just called trialSectionManager.stopManaging(). But still the clipping is reset somehow.
            ///     Ideas for why this might be necessary:
            ///         - Maybe we're not correctly swapping back to the original view from interface builder.
            ///         - Maybe the clipping settings are not saved when trialSectionManager saves and restores the view from IB
            trialSectionManager?.currentSection.imageView?.layer?.masksToBounds = false
            
            /// Randomly select 1 out of 25+1 messages
            ///     Note: If you want to test one of the rare ones, increase its `weight`
            
            var message: String = "Something went wrong! You shouldn't be seeing this."
            
            switch licenseState.licenseTypeInfo {
                
            case is MFLicenseTypeInfoFreeCountry:
                
                /// Case: FreeCountry
                
                /// Cast licenseTypeInfo
                guard let info = licenseState.licenseTypeInfo as? MFLicenseTypeInfoFreeCountry else {
                    fatalError("We're in the freeCountry switch case but casting to freeCountry type failed. (That should be impossible.)")
                }
                
                /// Get localized country name + flag emoji
                ///     Note: We only attempt to get the flagEmoji from the regionCode if getting the countryName from the regionCode actually worked. Otherwise flagEmoji getter might perhaps cause buffer overflows and stuff if the regionCode string is garbled up?
                let countryName: String? = Locale.current.localizedString(forRegionCode: info.regionCode)
                let flag: String? = (countryName == nil) ? nil : UIStrings.flagEmoji(info.regionCode)
                
                /// Apply fallbacks
                let countryName_ = countryName ?? "Unknown Country"
                let flag_ = flag ?? "🏁"

                /// Assemble message
                let countryString = String(format: "%@ %@", countryName_, flag_)
                message = String(format: MFLocalizedString("free-country", comment: ""), countryString)
                
            case is MFLicenseTypeInfoForce:
            
                /// Case: Force
                message = "The app will appear to be licensed due to the FORCE_LICENSED flag"
            
            default:
            
                /// Case: Default
                ///     -> Display 'thankyou for purchasing' message
                
                /// Validate:
                ///     license is one of the standard, personally purchased licenseTypes
                if !MFLicenseTypeIsPersonallyPurchased(licenseState.licenseTypeInfo) {
                    DDLogError("Error: Will display default `thankyou for buying` message on aboutTab but the license is of unexpected (not personally purchased) type \(type(of: licenseState.licenseTypeInfo))")
                    assert(false)
                }
                
                /**
                
                
                    Interesting thankyou messages (not direct translations of English) left by localizers that we removed when deleting stale strings [Oct 20 2025]
                        (Perhaps we could replace some of the other strings that are direct translations of the English version with these.)
                
                        Vietnamese
                        - 15 --- 🥛 Sữa tươi nguyên "trất" trăm phần trăm.
                        - 16 --- 🎸 Thưởng bạn một bản rockkkk nhé
                        - 17 --- 💃 ILU3000

                        Brazilian ones that would get removed
                        - 08 --- :) <- Minha expressão quando vi que você comprou o Mac Mouse Fix
                        - 11 --- 🚜 Deus ajuda quem cedo madruga :P
                        - 12 --- 🫕 Toda panela tem sua tampa!
                        - 14 --- 🕊️ Mais vale um pássaro na mão do que dois voando!
                        - 15 --- 🥛 Não adianta chorar pelo leite derramado.
                        - 16 --- 🎤 Quem canta seus males espanta.
                        - 17 --- 🏝️ O descanso é tão importante quanto o trabalho...
                        - 18 --- 🦄 Você pode não querer salvar o mundo, mas já está salvando o meu :)
                        - 19 --- 🏆 É dando que se recebe...
                        - 20 --- 🌍 A pressa é inimiga da perfeição... :)
                
                */
                
                let thankYouMessages = [

                    /// Common
                    ((key: "thanks.01", val: MFLocalizedStringOrEmptyString("thanks.01", comment: "Note: The weird thank-you messages are rare. Feel free to change them if you'd like to leave an easter egg. You can also leave them blank (insert a space character), just make sure to fill out thanks.01 - thanks.03")), weight: 1.0),
                    ((key: "thanks.02", val: MFLocalizedStringOrEmptyString("thanks.02", comment: "")), weight: 1.0),
                    ((key: "thanks.03", val: MFLocalizedStringOrEmptyString("thanks.03", comment: "")), weight: 1.0),
                    ((key: "thanks.04", val: MFLocalizedStringOrEmptyString("thanks.04", comment: "")), weight: 1.0),

                    /// Rare
                    ((key: "thanks.05", val: MFLocalizedStringOrEmptyString("thanks.05", comment: "")), weight: 0.1),
                    ((key: "thanks.06", val: MFLocalizedStringOrEmptyString("thanks.06", comment: "")), weight: 0.1),

                    /// Very rare
                    ((key: "thanks.09", val: MFLocalizedStringOrEmptyString("thanks.09", comment: "")), weight: 0.05),

                    /// Extremely rare
                    ((key: "thanks.10", val: MFLocalizedStringOrEmptyString("thanks.10", comment: ".")), weight: 0.01),
                    ((key: "thanks.13", val: MFLocalizedStringOrEmptyString("thanks.13", comment: "")), weight: 0.01),
                    ((key: "thanks.21", val: MFLocalizedStringOrEmptyString("thanks.21", comment: "")), weight: 0.01),
                    ((key: "thanks.22", val: MFLocalizedStringOrEmptyString("thanks.22", comment: "")), weight: 0.01),
                    ((key: "thanks.25", val: MFLocalizedStringOrEmptyString("thanks.25", comment: "")), weight: 0.01),
                ]

                let filteredThankYouMessages = thankYouMessages.filter { /// Allow localizers to leave the strings empty, just filter out the empty strings.
                    $0.0.val.withoutAnnotations().trimmingCharacters(in: .whitespacesAndNewlines) != "" /// Strings left empy by localizers also fallback to emptystring (See MFLocalizedStringOrEmptyString)
                                                                                                           ///  Subtle: Have to call `.withoutAnnotations()` *before* trimming whitespace since the zero-width annotations surround the content they're annotating now. [Oct 2025] Could instead use `removingAllWhitespace`.
                }
                if (filteredThankYouMessages.count > 0) {
                    message = Randomizer.select(from: filteredThankYouMessages).val
                } else {
                    /// If none of the thanks messages are available translated, we fall back to using an English string instead
                    message = _MFLocalizedString(Randomizer.select(from: thankYouMessages).key, /*fallBackToEmptyString*/false)
                }
            }
            
            /// Parse markdown in message
            let messageAttributed = MarkdownParser.attributedString(withCoolMarkdown: message, fillOutBase: false)!
            
            /// Replace text
            assignAttributedStringKeepingBase(&trialSectionManager!.currentSection.textField!.attributedStringValue, messageAttributed)
            
            /// Remove calendar image
            /// [Jul 2025]
            ///     The stackview will automatically adjust the layout after setting .isHidden
            ///     Before [Jul 2025], we used to hide the imageView by simply settings its .image to nil, but that won't cause the stackview to adapt its layout. So now we're setting .isHidden. To keep the existing behavior without introducing new bugs and edgecases, we also now unset .isHidden, whereever the .image is set to !=nil. Regex for `imageView.\.image` for context. This is code is horrible x| .
            trialSectionManager?.currentSection.imageView?.isHidden = true
            trialSectionManager?.currentSection.imageView?.image = nil
        
    }
    
    func updateUI_WithIsLicensedFalse(licenseConfig: MFLicenseConfig, trialState: MFTrialState) {
        
            /// Also see `updateUI_WithIsLicensedTrue()` - the first few lines are logically identical and should be kept in sync
            
            /// Valdiate
            assert(Thread.isMainThread)
            
            /// Guard: no change from 'current' values
            let isLicensed = false
            if currentIsLicensed == isLicensed &&
               currentLicenseConfig == licenseConfig &&
               currentTrialState == trialState
            {
                return
            }
            
            /// Update 'current' values
            ///     Note: We don't need to copy the values before we store them into the `current...` variables, because they are immutable
            currentIsLicensed = isLicensed
            currentLicenseConfig = licenseConfig
            currentTrialState = trialState
            
            /// Deactivate tracking area
            if let trackingArea = self.trackingArea {
                self.view.removeTrackingArea(trackingArea)
            }
            
            ///
            /// Setup trial section
            ///
            
            /// Begin managing
            trialSectionManager?.startManaging(licenseConfig: licenseConfig, trialState: trialState)
            
            /// Set textfield height
            ///     Necessary for y centering. Not sure why
            ///     Edit: Not necessary anymore since we're using the trialSectionManager. Not sure why.
            
    //        trialSectionManager!.trialSection.textField!.heightAnchor.constraint(equalToConstant: 20).isActive = true

            if trialState.trialIsActive {
                
                /// Update layout
                ///     So tracking area frames / bounds are correct
                ///     Update: (Oct 2024) I think we don't need the tracking areas anymore? IIRC they were originally used to change from displaying "Day x/30" to "Click here to Activate License" on hover. But we ended up turning the hover effect off. So I think the tracking areas might not be necessary
                trialSectionManager?.currentSection.needsLayout = true
                trialSectionManager?.currentSection.superview?.needsLayout = true
                trialSectionManager?.currentSection.superview?.layoutSubtreeIfNeeded()
                
                /// Setup tracking area
                trackingArea = NSTrackingArea(rect: trialSectionManager!.currentSection.superview!.bounds, options: [.activeInKeyWindow, .mouseEnteredAndExited], owner: self)
                trialSectionManager!.currentSection.superview!.addTrackingArea(trackingArea!)
                
            }
            else { /// Trial has expired
                
                /// Always show activateLicense button
                trialSectionManager?.showAlternate(animate: false)
            }
            
            ///
            /// Set up money section
            ///
            
            /// Swap out milkshake -> shopping bag
            ///     Don't know how to set scale pre macOS 11.0 Big Sur. So it'll just look a little crappy.
            ///     Alt idea for the symbol: "tag"
            
            self.moneyCellImage.imageScaling = .scaleNone
            if #available(macOS 11.0, *) {
                self.moneyCellImage.symbolConfiguration = .init(pointSize: 13, weight: .medium, scale: .large)
            }
            self.moneyCellImage.image = SFSymbolStrings.image(withSymbolName: "bag")
            
            /// Swap out link -> payButton
            
            /// Create paybutton
            
            let payButton = PayButton(title: MFLicenseConfigFormattedPrice(licenseConfig), action: {
                LicenseUtility.buyMMF(licenseConfig: licenseConfig, locale: Locale.current, useQuickLink: false)
            })
            
            /// Insert payButton into wrapper
            ///     We need a wrapper because the superView wants its subview to be full width, But we want the payButton to be left-aligned
            
            self.payButtonWrapper = NSView()
            self.payButtonWrapper!.translatesAutoresizingMaskIntoConstraints = false
            self.payButtonWrapper!.wantsLayer = true
            self.payButtonWrapper!.layer?.masksToBounds = false
            
            self.payButtonWrapper!.addSubview(payButton)
            NSLayoutConstraint.activate([
                self.payButtonWrapper!.topAnchor.constraint(equalTo: payButton.topAnchor),
                self.payButtonWrapper!.centerYAnchor.constraint(equalTo: payButton.centerYAnchor),
                self.payButtonWrapper!.leadingAnchor.constraint(equalTo: payButton.leadingAnchor)
            ])
            
            
            /// Create Apple Pay badge
            let image = NSImage(named: "ApplePay")!
            let badge = NSImageView(image: image)
            badge.translatesAutoresizingMaskIntoConstraints = false
            
            badge.enableAntiAliasing()

            if #available(macOS 10.14, *) {
                badge.contentTintColor = .labelColor
            }
            
            /// Insert Apple Pay badge into wrapper
            self.payButtonWrapper!.addSubview(badge)
            NSLayoutConstraint.activate([
                badge.centerYAnchor.constraint(equalTo: payButton.centerYAnchor),
                badge.leadingAnchor.constraint(equalTo: payButton.trailingAnchor, constant: 9),
                badge.widthAnchor.constraint(equalToConstant: 20)
            ])
            
            /// Insert wrapper into UI
            self.payButtonwrapperConstraints = transferredSuperViewConstraints(fromView: self.moneyCellLink, toView: self.payButtonWrapper!, transferSizeConstraints: false)
            self.moneyCell.addSubview(self.payButtonWrapper!)
            for c in self.payButtonwrapperConstraints {
                c.isActive = true
            }
            
            /// Hide link
            self.moneyCellLink.isHidden = true
        
    }
    
    /// Tracking area calllbacks
    
    override func mouseEntered(with event: NSEvent) {
        
        mfrun(CFRunLoopGetMain()) {
            self.trialSectionManager?.showAlternate(animate: true, hAnchor: .center)
        }
    }
    override func mouseExited(with event: NSEvent) {
        
        mfrun(CFRunLoopGetMain()) {
            self.trialSectionManager?.showInitial(animate: true, hAnchor: .center)
        }
    }
}
