//
// --------------------------------------------------------------------------
// HapticsController.h
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import <Foundation/Foundation.h>
#import "HIDPPProtocol.h"

NS_ASSUME_NONNULL_BEGIN

/// Non-blocking entry point for haptic feedback.
///
/// - `triggerOutcome:` must be called on `configRunLoop()` (IOThread in the helper). It reads the
///   cached config synchronously and hands a snapshot to a dedicated HID++ worker thread without
///   waiting for IOKit.
/// - The worker owns a separate IOHIDManager and run loop, discovers Logitech HID++ vendor
///   interfaces, resolves feature `0x19B0` through Root, checks the waveform capability mask and
///   sends HID++ reports. Device removal/reconnect is handled there; no IOKit call happens on
///   IOThread.
@interface HapticsController : NSObject

+ (void)load_Manual;
+ (void)configDidChange;
+ (void)triggerOutcome:(MFHapticsOutcome)outcome;

/// True while the worker has finished a handshake with a device that exposes feature `0x19B0`
/// and advertises at least one waveform. Thread-safe.
+ (BOOL)hasSupportedDevice;

@end

NS_ASSUME_NONNULL_END
