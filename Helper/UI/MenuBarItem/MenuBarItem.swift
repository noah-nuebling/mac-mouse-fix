//
// --------------------------------------------------------------------------
// MenuBarItem.swift
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2022
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

/// This uses non-reactive state management. It's so complicated even for this simple example!

/**
 Also see:
 https://github.com/noah-nuebling/mac-mouse-fix/issues/190
 
 */

import Foundation

@objc class MenuBarItem: NSObject {
    
    // MARK: Vars and outlets
    
    var topLevelObjects: NSArray? = []
    static var instance: MenuBarItem? = nil
    
    var statusItem: NSStatusItem? = nil
    @IBOutlet var menu: NSMenu!
    
    @IBOutlet weak var scrollEnabledItem: NSMenuItem!
    @IBOutlet weak var buttonsEnabledItem: NSMenuItem!
    
    @IBOutlet weak var appCompatItem: NSMenuItem!
    @IBOutlet var appCompatView: NSView!
    
    @IBOutlet weak var appCompatHintItem: NSMenuItem!
    @IBOutlet var appCompatHintView: NSView!

    var razerSetupSeparator: NSMenuItem?
    var razerSetupItem: NSMenuItem?
    
    // MARK: Init
    
    @objc static func load_Manual() {
        assertRunLoop(CFRunLoopGetMain())
        instance = MenuBarItem()
        Bundle.main.loadNibNamed(NSNib.Name("MenuBarItem"), owner: instance, topLevelObjects: &(instance!.topLevelObjects))
        instance?.load_Manual()
    }
    
    func load_Manual() {
        
        /// Setup statusbar item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem?.autosaveName = "MMFMenuBarItem" /// Probably unnecessary
        statusItem?.button?.title = ""
        let image = NSImage(named: "CoolMenuBarIcon")
        statusItem?.button?.image = image
        statusItem?.menu = menu
        //statusItem?.isVisible = false /// This makes the item forget its position when restarting the computer

        /// Turn off menuItem autoenabling
        ///     So we can control enabling through SwitchMaster
        statusItem?.menu?.autoenablesItems = false
        
        /// Setup group menu item
        /// `.indentationLevel` doesn't work. Do indentation in IB autolayout instead
        appCompatItem.view = appCompatView
        
        /// Turn off group item
        //menu.removeItem(appCompatItem)

        /// Setup hint menu item
        appCompatHintItem.view = appCompatHintView
        
        /// Turn off hint
        menu.removeItem(appCompatHintItem)

        /// Explicit Razer Basilisk V3 X HyperSpeed setup entry.
        /// Hidden unless a Razer V3 X is actually attached; refreshed from DeviceManager events.
        let razerSetupItem = NSMenuItem(title: "Configure Razer Basilisk V3 X Side Buttons",
                                        action: #selector(configureRazerSideButtons(_:)),
                                        keyEquivalent: "")
        razerSetupItem.target = self
        razerSetupItem.isHidden = true
        let razerSetupSeparator = NSMenuItem.separator()
        razerSetupSeparator.isHidden = true
        menu.addItem(razerSetupSeparator)
        menu.addItem(razerSetupItem)
        self.razerSetupSeparator = razerSetupSeparator
        self.razerSetupItem = razerSetupItem
        
        /// Load state
        MenuBarItem.reload()
    }
    
    // MARK: SwitchMaster interface
    
    static func enableButtonsItem(_ enable: Bool) { /// Note: [Mar 2025] 'enabled' doesn't mean the item is checked. It means that it's clickable and not grayed-out.
        assertRunLoop(CFRunLoopGetMain())
        instance?.buttonsEnabledItem.isEnabled = enable

    }
    static func enableScrollItem(_ enable: Bool) {
        assertRunLoop(CFRunLoopGetMain())
        instance?.scrollEnabledItem.isEnabled = enable
    }
    
    static func buttonsItemIsEnabled() -> Bool { /// This is for introspection for debugging SwitchMaster
        assertRunLoop(CFRunLoopGetMain())
        return instance?.buttonsEnabledItem.isEnabled ?? false
    }
    static func scrollItemIsEnabled() -> Bool {
        assertRunLoop(CFRunLoopGetMain())
        return instance?.scrollEnabledItem.isEnabled ?? false
    }

    /// Only show the Razer-specific setup entry while a Razer Basilisk V3 X HyperSpeed is attached.
    /// Must be called on the event tap run loop (same run loop as DeviceManager state).
    @objc static func updateRazerSetupItemVisibility() {
        assertRunLoop(IOThread.runLoop())
        var hasRazerV3X = false
        for case let device as Device in DeviceManager.attachedDevices {
            if device.razerSideButtons != nil {
                hasRazerV3X = true
                break
            }
        }
        let visible = hasRazerV3X
        mfrun(CFRunLoopGetMain()) {
            instance?.razerSetupSeparator?.isHidden = !visible
            instance?.razerSetupItem?.isHidden = !visible
        }
    }
    
    // MARK: Reload
    
    @objc static func reload() {

        assertRunLoop(IOThread.runLoop())

        let shouldShow = config("General.showMenuBarItem") as? Bool ?? false
        mfrun(CFRunLoopGetMain()) {
            instance?.statusItem?.isVisible = shouldShow
        }

        let buttonsKilled = config("General.buttonKillSwitch") as? Bool ?? false
        let scrollKilled = config("General.scrollKillSwitch") as? Bool ?? false
        
        if shouldShow {

            mfrun(CFRunLoopGetMain()) {
                instance?.buttonsEnabledItem.state = !buttonsKilled ? .on : .off
                instance?.scrollEnabledItem.state = !scrollKilled ? .on : .off
            }
            
        }
        else {

            /// Disable all settings from the menuItem, if the menuItem is disabled
            /// Need to do the killed check to prevent infinite loops. (Not sure if true anymore). This would be easier if we just used the reactive ConfigValue instead.
            
            if (buttonsKilled || scrollKilled) {
                setConfig("General.scrollKillSwitch", false as NSObject)
                setConfig("General.buttonKillSwitch", false as NSObject)
                commitConfig()
            }
        }

        MenuBarItem.updateRazerSetupItemVisibility()
    }
    
    // MARK: IBActions
    
    @IBAction func openMMF(_ sender: Any) {
        assertRunLoop(CFRunLoopGetMain())
        HelperUtility.openMainApp()
    }
    
    @IBAction func disableScroll(_ sender: NSMenuItem) {
        assertRunLoop(CFRunLoopGetMain())
        // TODO: Fix bug where scrolling freezes after turning smooth scroll back on
        
        /// Toggle
        sender.state = sender.state == .on ? .off : .on
        /// Set to config
        let killed = sender.state != .on
        mfrun(IOThread.runLoop()) {
            setConfig("General.scrollKillSwitch", killed as NSObject)
            commitConfig()
        }
    }
    
    @IBAction func disableButtons(_ sender: NSMenuItem) {
        assertRunLoop(CFRunLoopGetMain())
        /// Toggle
        sender.state = sender.state == .on ? .off : .on
        /// Set to config
        let killed = sender.state != .on
        mfrun(IOThread.runLoop()) {
            setConfig("General.buttonKillSwitch", killed as NSObject)
            commitConfig()
        }
    }

    @IBAction func configureRazerSideButtons(_ sender: Any) {
        RazerBLEBindingConfigurator.shared().configureV3XSideButtons { success, message in
            let alert = NSAlert()
            alert.alertStyle = success ? .informational : .warning
            alert.messageText = success ? "Razer Basilisk V3 X Side Buttons Configured" : "Could not Configure Razer Basilisk V3 X Side Buttons"
            alert.informativeText = message
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }
    
    @IBAction func checkUpdates(_ sender: Any) {
        
        /// Implement?
    }
    
}
