//
// --------------------------------------------------------------------------
// Buttons.swift
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2022
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

/// TODO?: Use dispatchQueue.
///     I'm not sure the DispatchQueue is neccesary, because all the interaction with this class are naturally spaced out in time, so there's a very low chance of race conditions)

import Cocoa

@objc class Buttons: NSObject {
    
    /// Ivars
    static private var clickCycle = ClickCycle()
    static private var buttonModifiers = ButtonModifiers()
    @objc static var useButtonModifiers = false
    
    /// Vars that we only update once per clickCycle
    static var remaps = NSDictionary()
    static var modifiers = NSDictionary()
    static var modifications = NSDictionary()
    static var maxClickLevel: Int = -1
    
    /// Init
    private static var isInitialized = false
    private static func coolInitialize() {
        isInitialized = true
    }
    
    /// Handling input
    
    @objc static func handleInput(device: Device, button: NSNumber, downNotUp mouseDown: Bool, event: CGEvent) -> MFEventPassThroughEvaluation {
        if !CFEqual(CFRunLoopGetCurrent(), IOThread.runLoop()) {
            mfrun(IOThread.runLoop()) {
                _ = self.handleInput(device: device, button: button, downNotUp: mouseDown, event: event)
            }
            return .refusal
        }
        assertRunLoop(IOThread.runLoop())
        
        let passThroughEvaluation = MFEventPassThroughEvaluation.refusal
        
        DDLogInfo("[SMARTSHIFT] Buttons.swift handleInput - device: \(device.name()), button: \(button), down: \(mouseDown)")
        
            /// Init
        if !isInitialized { coolInitialize() }
        
        /// Update stuff when clickCycle starts
        
        let clickCycleIsActive = clickCycle.isActiveFor(device: device.uniqueID(), button: button)
        if mouseDown && !clickCycleIsActive {
            
            /// Update active device and app overrides under pointer
            HelperState.shared.updateActiveDevice(event: event)
            if !Remap.addModeIsEnabled {
                _ = Config.shared.loadOverridesForAppUnderMousePointerWithEvent(event)
            }
            
            /// Update modifications
            self.remaps = Remap.remaps
            self.modifiers = Modifiers.modifiers(with: event)
            self.modifications = Remap.modifications(withModifiers: modifiers) ?? NSDictionary()
            
            /// Get max clickLevel
            self.maxClickLevel = 0
            if mouseDown {
                self.maxClickLevel = RemapsAnalyzer.maxLevel(forButton: button, remaps: self.remaps, modificationsActingOnThisButton: modifications)
                DDLogInfo("Buttons: maxClickLevel=\(self.maxClickLevel), addMode=\(Remap.addModeIsEnabled), modifiersEnabled=\(useButtonModifiers)")
            }
            
        } else if self.remaps.count == 0 {
            self.remaps = Remap.remaps
        }
        let remaps = self.remaps
        
        /// Decide passthrough
        if self.maxClickLevel == 0 {
            DDLogInfo("[SMARTSHIFT] Buttons.swift handleInput - passthrough approved (maxClickLevel == 0)")
            return MFEventPassThroughEvaluation.approval
        }
        
        /// Dispatch through clickCycle
        clickCycle.handleClick(device: device, button: ButtonNumber(truncating: button), downNotUp: mouseDown, maxClickLevel: maxClickLevel,
                               triggerCallback: { triggerPhase, clickLevel, device, buttonNumber, onRelease in
            ///
            /// Update modifiers
            ///
            
            if useButtonModifiers {
                
                if triggerPhase == .press {
                    self.buttonModifiers.update(withButton: MFMouseButtonNumber(button.uint32Value), clickLevel: clickLevel, downNotUp: true)
                    onRelease.append {
                        self.buttonModifiers.update(withButton: MFMouseButtonNumber(button.uint32Value), clickLevel: clickLevel, downNotUp: false)
                    }
                }
            }
            
            ///
            /// Send triggers
            ///
            
            /// Debug
            DDLogDebug("triggerCallback - lvl: \(clickLevel), phase: \(triggerPhase), btn: \(buttonNumber), dev: \"\(device.name())\"")
            
            /// Asses 'mappingLandscape'
            ///     In theory we only have to do this on mouse down, because on mouse up the clickLevel doesn't change, and so no params for `assessMappingLandscape()` change
            
            var clickActionOfThisLevelExists: ObjCBool = false
            var effectForMouseDownStateOfThisLevelExists: ObjCBool = false
            var effectOfGreaterLevelExists: ObjCBool = false
            
            RemapsAnalyzer.assessMappingLandscape(withButton: button as NSNumber, level: clickLevel as NSNumber, modificationsActingOnThisButton: modifications, remaps: remaps, thisClickDoBe: &clickActionOfThisLevelExists, thisDownDoBe: &effectForMouseDownStateOfThisLevelExists, greaterDoBe: &effectOfGreaterLevelExists)
            
            /// Create trigger -> action map based on mappingLandscape
            
            var map: [ClickCycleTriggerPhase: (String, MFActionPhase)] = Dictionary(minimumCapacity: 3)
            
            /// Map for click actions
            if clickActionOfThisLevelExists.boolValue {
                if effectOfGreaterLevelExists.boolValue {
                    map[.levelExpired]          = ("click", kMFActionPhaseCombined)
                } else if effectForMouseDownStateOfThisLevelExists.boolValue {
                    map[.release]               = ("click", kMFActionPhaseCombined)
//                    map[.releaseFromHold]       = ("click", kMFActionPhaseCombined)
                } else {
                    map[.press]                 = ("click", kMFActionPhaseStart)
                }
            }
            
            /// Map for hold actions
            if effectForMouseDownStateOfThisLevelExists.boolValue {
                // A drag can start after the hold timer. During recording, let
                // drag/scroll consume the cycle first and commit a stationary
                // hold only on release. Configured actions still fire on time.
                if let levels = modifications[button] as? NSDictionary,
                   let actions = levels[clickLevel] as? NSDictionary,
                   let holds = actions["hold"] as? [NSDictionary],
                   holds.first?[kMFActionDictKeyType] as? String == kMFActionDictTypeAddModeFeedback {
                    if Remap.addModeIsEnabled {
                        map[.releaseFromHold] = ("hold", kMFActionPhaseCombined)
                    }
                } else {
                    map[.hold] = ("hold", kMFActionPhaseStart)
                }
            }
            
            /// Get action for current trigger
            ///     This code is horrible to write in Swift. Deal with remapsDict in Objc whenever possible
            
            /// Get actionArray
            guard
                let (duration, startOrEnd) = map[triggerPhase],
//                let m1 = modifications[button] as? [AnyHashable: Any],
                let m1 = modifications.object(forKey: button) as? NSDictionary,
//                let m2 = m1[clickLevel as NSNumber] as? [AnyHashable: Any],
                let m2 = m1.object(forKey: clickLevel) as? NSDictionary,
//                let m3 = m2[duration],
                let actionArray = m2.object(forKey: duration) as? NSArray /// Not nil -> a click/hold action does exist for this button + level + duration
//                let actionArray = m3 as? [[AnyHashable: Any]]
            else {
                return /// Return if there's no action array to send
            }
            
            /// Add modifiers to actionArray for addMode. See Remap -> addMode for context
            ///     Edit: We don't need this anymore now that we're using the addModeSwizzler
//            if actionArray[0][kMFActionDictKeyType] as! String == kMFActionDictTypeAddModeFeedback {
//                actionArray[0][kMFRemapsKeyModificationPrecondition] = self.modifiers
//            }
            
            /// Notify TrialCounter.swift
            TrialCounter.shared.handleUse()
            
            /// Execute actionArray
            if startOrEnd == kMFActionPhaseCombined {
                Actions.executeActionArray(actionArray, phase: kMFActionPhaseCombined)
            } else if startOrEnd == kMFActionPhaseStart {
                Actions.executeActionArray(actionArray, phase: kMFActionPhaseStart)
                onRelease.append {
                    DDLogDebug("triggerCallback - unconditionalRelease button \(button)")
                    Actions.executeActionArray(actionArray, phase: kMFActionPhaseEnd)
                }
            }
            
            /// Notify triggering button
            ///     For levelExpired and .releaseFromHold, we know that the clickCycle will be killed right after this callback.
            ///     In that case it might not be necessary to notify the triggering button.
            ///     Edit: We also want to kill the triggering button as a modifier though
            self.handleButtonHasHadDirectEffect_Unsafe(device: device, button: button)
            
            /// Notify modifiers
            ///     (Probably unnecessary, because the only modifiers that can be "deactivated" are buttons. And since there's only one clickCycle, any buttons modifying the current one should already be zombified)
            ///
            Modifiers.handleModificationHasBeenUsed()
        })
        
        return passThroughEvaluation
    }
    
    
    /// Effect feedback
    
    @objc static func handleButtonHasHadDirectEffect(device: Device, button: NSNumber) {
        handleButtonHasHadDirectEffect_Unsafe(device: device, button: button)
    }
    
    @objc static func handleButtonHasHadDirectEffect_Unsafe(device: Device, button: NSNumber) {
        /// Validate
        /// Might wanna `assert(clickCycleIsActive)`
        assert(isInitialized)
        /// Do stuff
        if self.clickCycle.isActiveFor(device: device.uniqueID(), button: button) {
            self.clickCycle.kill()
        }
        if useButtonModifiers {
            self.buttonModifiers.killButton(MFMouseButtonNumber(rawValue: button.uint32Value)) /// Not sure abt this
        }
    }
    
    @objc static func handleButtonHasHadEffectAsModifier(button: NSNumber) {
        if CFEqual(CFRunLoopGetCurrent(), IOThread.runLoop()) {
            handleButtonHasHadEffectAsModifier_Unsafe(button: button)
        } else {
            mfrun(IOThread.runLoop()) {
                handleButtonHasHadEffectAsModifier_Unsafe(button: button)
            }
        }
    }
    
    @objc static func handleButtonHasHadEffectAsModifier_Unsafe(button: NSNumber) {
        /// Validate
        /// Might wanna `assert(buttonIsHeld)`
        assert(isInitialized)
        /// Do stuff
        if self.clickCycle.isActiveFor(button: button) {
            self.clickCycle.kill()
        }
    }
    
    @objc static func resetAll() {
        let block = {
            DDLogInfo("Buttons: resetAll invoked - clearing clickCycle and buttonModifiers")
            clickCycle.reset()
            if useButtonModifiers {
                buttonModifiers.resetAll()
            }
        }
        if CFEqual(CFRunLoopGetCurrent(), IOThread.runLoop()) {
            block()
        } else {
            mfrun(IOThread.runLoop(), block)
        }
    }
    
    /// Interface for accessing submodules
    
//    @objc static func getActiveButtonModifiers_Unsafe(device: Device) -> [[String: Int]] {
//        return modifierManager.getActiveButtonModifiersForDevice(device: device)
//    }
    
}
