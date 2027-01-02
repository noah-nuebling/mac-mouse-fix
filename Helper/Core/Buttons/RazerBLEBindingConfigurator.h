//
// --------------------------------------------------------------------------
// RazerBLEBindingConfigurator.h
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Explicit, user-triggered setup for the Razer Basilisk V3 X HyperSpeed over Bluetooth.
///
/// The V3 X exposes its side buttons through the mouse's onboard button bindings. This writes the
/// canonical layout over the Razer BLE vendor service:
///   slot 0x04 (front side button)       -> HID Back (mouse Button 4)
///   slot 0x05 (back side button)        -> HID Forward (mouse Button 5)
///   slot 0x39 (Hypershift / Sniper)     -> keyboard F13, which RazerSideButtons maps to Button 6
///
/// It is never run automatically; users invoke it explicitly (menu bar item or
/// `macmousefix:configure-razer-v3x`) so their existing Synapse/onboard macros are not overwritten silently.
@interface RazerBLEBindingConfigurator : NSObject

+ (instancetype)shared;

/// Serialized: a second call while a configuration is in progress fails.
/// completion is called on the main thread.
- (void)configureV3XSideButtonsWithCompletion:(void (^ _Nullable)(BOOL success, NSString *message))completion;

@end

NS_ASSUME_NONNULL_END
