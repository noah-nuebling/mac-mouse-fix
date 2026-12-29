//
// --------------------------------------------------------------------------
// HapticsConfig.h
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import <Foundation/Foundation.h>
#import "HIDPPProtocol.h"

NS_ASSUME_NONNULL_BEGIN

/// Cached, validated view of the `Haptics` config section. Lives on `configRunLoop()` (IOThread in
/// the helper). The HID transport worker receives value snapshots and never touches `Config`.
@interface HapticsConfig : NSObject

+ (void)reload;

+ (BOOL)enabled;
+ (uint8_t)intensity;
+ (uint8_t)waveformID;
+ (BOOL)shouldTriggerOutcome:(MFHapticsOutcome)outcome;
/// The configured waveform for one gesture outcome. Falls back to the global `Haptics.waveform`
/// when the per-gesture override is missing, invalid, or `-1` ("use default").
+ (uint8_t)waveformIDForOutcome:(MFHapticsOutcome)outcome;

@end

NS_ASSUME_NONNULL_END
