//
// --------------------------------------------------------------------------
// RazerSideButtons.h
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CGEvent.h>
#import <IOKit/hid/IOHIDDevice.h>

NS_ASSUME_NONNULL_BEGIN

/// Reads the keyboard-report side buttons of the Razer Basilisk V3 X HyperSpeed (BSK V3 X HS) over Bluetooth.
///
/// The mouse can report its side buttons as keyboard usages on report ID 6 instead of as mouse buttons.
/// The first two side buttons (slots 4 and 5) should stay on their standard HID Back/Forward bindings and
/// are handled by the normal mouse button pipeline. The third side button (slot 57 / Hypershift / Sniper)
/// does not have a spare standard mouse button usage in the HID descriptor, so it can be bound to F13 in
/// the mouse's onboard profile and mapped to virtual mouse Button 6 here. We inject regular
/// OtherMouseDown / OtherMouseUp events at the HID tap so the rest of the button pipeline treats it like
/// any other mouse button.
@interface RazerSideButtons : NSObject

/// nil unless device is a known Razer Basilisk V3 X HyperSpeed over Bluetooth.
/// opened: whether IOHIDDeviceOpen succeeded. If not, it's tried again while listening.
+ (instancetype _Nullable)sideButtonsForDevice:(IOHIDDeviceRef)device opened:(BOOL)opened;

@property (nonatomic, copy, nullable) BOOL (^userIsActive)(void);

/// During stop, handle each release synchronously. Return YES to forward it past the Helper's HID tap.
@property (nonatomic, copy, nullable) BOOL (^handleReleaseOnStop)(NSNumber *button, CGEventRef event);

/// Start and stop on the run loop that schedules the HID manager.
- (void)startOnRunLoop:(CFRunLoopRef)runLoop;

/// Releases held buttons and stops listening. Idempotent.
- (void)stop;

@end

NS_ASSUME_NONNULL_END
