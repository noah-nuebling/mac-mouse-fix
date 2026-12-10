//
// --------------------------------------------------------------------------
// LicenseSheetController.swift
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2022
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

import Cocoa

@MainActor /// [Jun 2025] Don't think this needs to be @MainActor but it's easier to just make all the Licensing stuff MainActor. (See discussion in `License/README.md`)
@objc class LicenseSheetController: NSViewController, NSTextFieldDelegate {

    /// Vars
    
    private static var openInstance: LicenseSheetController? = nil
    
    private var initialKey: String? = nil
    @Atomic private var isProcessing = false /// Not sure atomic is necessary
    
    /// IBActions & outlets
    
    @IBOutlet weak var licenseField: NSTextField!
    
    @IBOutlet weak var activateLicenseButton: NSButton!
    @IBAction func back(_ sender: Any) {
        LicenseSheetController.remove()
    }
    
    @IBAction func activateLicense(_ sender: Any) {
        
        /// Define onComplete actions
        
        /// Set flag
        ///     To prevent race conditions
        
        if isProcessing { return }
        isProcessing = true
        
        let onComplete = {
            self.isProcessing = false
            MainAppState.shared.aboutTabController?.updateUIToCurrentLicense() /// This might be sorta inefficient. Could we optimize by only calling this in certain cases or passing in our MFLicenseState?
            MFMessagePort.sendMessage("terminate", withPayload: nil, waitForReply: false) /// Restart helper
        }
        
        /// Gather info
        
        let key = licenseField.stringValue
        
        let isEmpty = key.isEmpty
        let isDifferent = key != initialKey
        
        /// Validate
        
        if isEmpty {
            assert(isDifferent) /// Otherwise the button should be deactivated
        }
        
        /// Deactivate license
        
        if isEmpty && isDifferent {
            
            /// Delete the license from secureStorage
            do {
                /// Read
                var dict: NSMutableDictionary? = nil
                let err = readSecureStorage(/*callerName*/"LicenseSheetController.activateLicense", &dict)
                if err == kSecureStorageReadError_UnexpectedError { self.isProcessing = false; return } /// Abort on failure. For *activations*, we report this via `kMFLicenseErrorCode_KeychainError` and `displayUserFeedback()`, but for *deactivations* this would require refactor. Should be super rare and not consequential [Oct 2026]

                /// Modify
                dict?.removeObject(forCoolKeyPath: "License.key")

                /// Write
                let success = writeSecureStorage(/*callerName*/"LicenseSheetController.activateLicense", dict, err)
                if !success { self.isProcessing = false; return } /// Abort on failure
            }

            /// Close sheet
            LicenseSheetController.remove()
            
            /// Show message
            LicenseToasts.showDeactivationToast()
            
            /// Wrap up
            onComplete()
            
            /// Return
            return
        }
        
        ///
        /// Server validation
        ///
        
        /// Display loading indicator
        ///     Note: Not necessary, the UI response is super fast
        
        /// Ask server
        
        /// Start an async context
        /// Notes
        /// - @MainActor so all licensing code runs on the mainthread.
        
        Task.init(priority: .userInitiated, operation: { @MainActor in assert(Thread.isMainThread)
            
            /// Get licenseConfig
            /// Notes:
            /// - Instead of getting the licenseConfig every time, we could also use cached LicenseConfig, if we update it once on app start. The `URLSession` class that `LicenseConfig.get()` uses internally also has built-in caching. Maybe we should use that?
            ///     Update: (Oct 2024) GetLicenseConfig.get() now internally uses `inMemoryCache`. See implementation for more.
            let licenseConfig = await GetLicenseConfig.get()
            
            /// Determine if this is a licenseKey *activation* or just a *check*
            ///     We activate if this is a a fresh licenseKey, different from the key that was already activated and stored. Meaning that the user changed the licenseKey in the textbox before they clicked "Activate License"
            let isActivation = isDifferent
            
            /// Ask licenseServer
            ///     Note: (Nov 2024) If the licenseServer responds with a clear "yes"/"no" to the question "is this licenseValid", then the cache will get overriden with the server's response, which I think is desirable? (So we don't keep using old cached values after activating a new license.)
            var (state, error) = await GetLicenseState.licenseStateFromServer(key: key,
                                                                              incrementActivationCount: isActivation, /// Increasing the activationCount (aka usageCount) is the main difference between activating and checking a license
                                                                              licenseConfig: licenseConfig)
            /// Determine success
            /// Notes:
            ///     (The following note is outdated as of Oct 2024 because we're now directly using the lower-level function to talk the licenseServer, instead of using the higher-level function that applies freeCountry overrides and stuff.)
            ///     - By checking for valueFreshness we filter out the case where there's no internet but the cache still tells us it's licensed
            ///         The way things are currently set up this leads to weird behaviour when activating a license without internet in freeCountries: If the cache says it's licensed, users will get the no internet error, but if the cache says it's not licensed. Users will get the it's free in your country message. This is because the freeCountry overrides inside activateLicense only take effect if isLicensed is false. This is slightly weird but it's such a small edge case that I don't think it matters. Although it hints that it might be more logical to change the logic for applying the freeCountry overrides.
            var successfullyActivatedLicense = state?.isLicensed ?? false

            /// Store new licenseKey
            if isActivation && successfullyActivatedLicense {
                /// Validate
                if !MFLicenseTypeRequiresValidLicenseKey(state?.licenseTypeInfo) {
                    DDLogError("Error: Will store licenseKey but license has type that doesn't appear to require valid license key. (Doesn't make sense) License state: \(state.map { String(describing: $0) } ?? "<nil>")")
                    assert(false)
                }
                
                /// Store licenseKey in secureStorage
                do {
                    /// Read
                    var dict: NSMutableDictionary? = nil
                    var readError = readSecureStorage(/*callerName*/"LicenseSheetController.activateLicense", &dict)
                    if readError == kSecureStorageReadError_UnexpectedError {
                        readError = kSecureStorageReadError_ForceWrite; /// Try to force the write regardless of the readError. Failing to store the user's licenseKey would be worse than overriding anything else in the SecureStorage (just the trial data [Oct 2026])
                        dict = [:]
                    }

                    /// Modify
                    dict?.setObject(key as NSObject, forCoolKeyPath: "License.key")

                    /// Write
                    let success = writeSecureStorage(/*callerName*/"LicenseSheetController.activateLicense", dict, readError)
                    if !success {
                        successfullyActivatedLicense = false
                        error = NSError(domain: MFLicenseErrorDomain, code: kMFLicenseErrorCode_KeychainError, userInfo: nil) /// [Oct 2026] Overrides the serverError? Don't think that can happen
                    }
                }


            }
            /// Get licenseState override
            ///     Explanation: Even if the server says the license is not valid, there might be special conditions that render the app activated regardless - and we wanna tell the user about this.
            let licenseStateOverride = successfullyActivatedLicense ? nil : await GetLicenseState.licenseStateFromOverrides()
        
            /// Validate
            if let override = licenseStateOverride {
                assert(override.isLicensed == true)
            }
            
            /// Dispatch to mainThread because UI stuff needs to be controlled by main. || Update: [Jun 2025] All license stuff is on the mainThread now, so this is probably unnecessary.
            mfrun(CFRunLoopGetMain()) {
            
                /// Display user feedback
                self.displayUserFeedback(successfullyActivatedLicense: successfullyActivatedLicense,
                                         licenseTypeInfo: state?.licenseTypeInfo,
                                         licenseTypeInfoOverride: licenseStateOverride?.licenseTypeInfo,
                                         error: error,
                                         key: key,
                                         isActivation: isActivation)
                
                /// Wrap up
                onComplete()
            }
            
        })
    }
    
    /// Helper for activateLicense
    
    fileprivate func displayUserFeedback(successfullyActivatedLicense: Bool, licenseTypeInfo: MFLicenseTypeInfo?, licenseTypeInfoOverride: MFLicenseTypeInfo?, error: NSError?, key: String, isActivation: Bool) {

        /// Validate
        if (successfullyActivatedLicense) {
            assert(licenseTypeInfo != nil)
        }
        
        if successfullyActivatedLicense /** server says the license is valid and license has been stored in keychain successfully [Oct 2026] */ {

            /// Dismiss
            LicenseSheetController.remove()
            
            /// Validate:
            ///     license is one of the licenseTypes that requires entering a valid license key.
            if !MFLicenseTypeRequiresValidLicenseKey(licenseTypeInfo) {
                DDLogError("Error: Will display default 'license has been activated' message but license has type that doesn't require valid license key (how can you 'activate' a license without a license key?) Type of the license: \(type(of: licenseTypeInfo))")
                assert(false)
            }
            
            LicenseToasts.showSuccessToast(isActivation)
            
        } else /** server failed to validate license */ {
            
            LicenseToasts.showErrorToast(error,licenseTypeInfoOverride, key)
            
        }
    }
    
    /// licenseField delegate
    
    func controlTextDidChange(_ obj: Notification) {
        
        /// Trim whitespace
        /// [Jul 2025] This fixes common issues, which you can reproduce like this: Open one of Gumroad's license-key emails, and simply drag slightly too far when selecting the license key for copy-pasting, then you'd select an extra linebreak.
        let str = NSMutableString(string: licenseField.stringValue)
        str.replaceCharacters(fromSet: (NSCharacterSet.whitespacesAndNewlines as NSCharacterSet), withString: "")
        licenseField.stringValue = str as String
        
        /// Update UI
        updateUIToLicenseField()
        
        /// Hacky fix
        ///     Problem: (On macOS 15.5 Sequoia, MMF 3.0.5, 2018 Mac Mini) When you insert text that's long enough to make the textField horizontally scrollable, and then you delete it all at once, the placeholder text becomes off-center. Once you enter text again, everything centers itself again.
        if licenseField.stringValue == "" {
            licenseField.stringValue = "xxx"
            licenseField.layoutSubtreeIfNeeded()
            licenseField.stringValue = ""
        }
    }
    
    
    /// Helper for controlTextDidChange
    fileprivate func updateUIToLicenseField() {
        
        let key = licenseField.stringValue
        let isEmpty = key.isEmpty
        let isDifferent = key != initialKey
        
        activateLicenseButton.title = MFLocalizedString("license-button.activate", comment: "")
        activateLicenseButton.isEnabled = true
        activateLicenseButton.bezelColor = nil
        activateLicenseButton.keyEquivalent = "\r"
        
        if isEmpty {
            if !isDifferent {
                activateLicenseButton.isEnabled = false
            } else {
                activateLicenseButton.title = MFLocalizedString("license-button.deactivate", comment: "")
                activateLicenseButton.bezelColor = .systemRed
                activateLicenseButton.keyEquivalent = ""
            }
        }
    }
    
    /// Init
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        /// Note:
        ///     (Oct 2024) This is the only thing that updates `self.initialKey`. After activating a new key, this needs to be called, otherwise things break.
        ///         TODO: Check if this is always called after activating a new key.
        
        /// Adjust look for macOS Tahoe
        if #available(macOS 26.0, *) {
            self.view.prefersCompactControlSizeMetrics = true;
        }
        
        /// Load existing key into licenseField
        var dict: NSMutableDictionary? = nil
        let _: SecureStorageReadError = readSecureStorage(/*callerName*/"LicenseSheetController.viewDidLoad", &dict)
        let key: String = dict?.object(forCoolKeyPath: "License.key") as? String ?? "" /// Empty string works, not reason to branch on`SecureStorageReadError`, I think [Oct 2026]

        licenseField.stringValue = key
        initialKey = key
        
        /// Update UI
        updateUIToLicenseField()
        
        /// Init isProcessing flag
        isProcessing = false
    }
    
    /// Interface
    
    @objc static func add() {
        
        assert(Thread.isMainThread)
        
        if openInstance != nil { return }
        openInstance = LicenseSheetController()
        
        guard let tabViewController = MainAppState.shared.tabViewController else { assert(false); return }
        tabViewController.presentAsSheet(openInstance!)
    }
    
    @objc static func remove() {
        
        assert(Thread.isMainThread)
        
        guard let tabViewController = MainAppState.shared.tabViewController else { assert(false); return }
        guard let openInstance else { DDLogDebug("LicenseSheetController.remove() called even though openInstance is nil"); return } /// self.openInstance is nil when clicking the back button before the server can respond to clicking the "Activate License" button which will lead to remove() being called twice – This is relevant when the server takes a while to respond. This caused crashes for Ali in this email: (message:<C1EE2023-A0D4-4E24-997F-CAED98598A3A@gmail.com>)
        tabViewController.dismiss(openInstance)
        self.openInstance = nil
    }
    
    /// Define errors
    
//    private enum LicenseSheetError: Error {
//    case noChange
//    }
}
