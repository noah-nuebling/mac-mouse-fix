//
// --------------------------------------------------------------------------
// HapticsConfig.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import "HapticsConfig.h"
#import "HapticsController.h"
#import "Config.h"
#import "Threads.h"

@implementation HapticsConfig

static NSDictionary *_hapticsRaw;

+ (void)reload {
    assertRunLoop(configRunLoop());

    NSObject *raw = config(@"Haptics");
    NSDictionary *new = [raw isKindOfClass:NSDictionary.class] ? (NSDictionary *)raw : nil;
    if (new == _hapticsRaw || [new isEqual:_hapticsRaw]) return;

    _hapticsRaw = [new copy];
    [HapticsController configDidChange];
}

+ (BOOL)enabled {
    assertRunLoop(configRunLoop());
    id value = _hapticsRaw[@"enabled"];
    return [value isKindOfClass:NSNumber.class] ? [(NSNumber *)value boolValue] : NO;
}

+ (uint8_t)intensity {
    assertRunLoop(configRunLoop());
    id value = _hapticsRaw[@"intensity"];
    NSInteger intensity = [value isKindOfClass:NSNumber.class] ? [(NSNumber *)value integerValue] : 50;
    return (uint8_t)MAX(0, MIN(100, intensity));
}

+ (uint8_t)waveformID {
    assertRunLoop(configRunLoop());
    id value = _hapticsRaw[@"waveform"];
    NSInteger waveform = [value isKindOfClass:NSNumber.class] ? [(NSNumber *)value integerValue] : MFHapticsWaveformSharpStateChange;
    if (waveform < 0 || waveform > 31) return MFHapticsWaveformSharpStateChange;
    return (uint8_t)waveform;
}

+ (BOOL)shouldTriggerOutcome:(MFHapticsOutcome)outcome {
    assertRunLoop(configRunLoop());
    if (![self enabled]) return NO;

    id gestures = _hapticsRaw[@"gestures"];
    if (![gestures isKindOfClass:NSDictionary.class]) return NO;
    id value = ((NSDictionary *)gestures)[MFHapticsOutcomeConfigKey(outcome)];
    return [value isKindOfClass:NSNumber.class] ? [(NSNumber *)value boolValue] : NO;
}

+ (uint8_t)waveformIDForOutcome:(MFHapticsOutcome)outcome {
    assertRunLoop(configRunLoop());

    uint8_t fallback = [self waveformID];
    id waveforms = _hapticsRaw[@"gestureWaveforms"];
    if (![waveforms isKindOfClass:NSDictionary.class]) return fallback;

    id value = ((NSDictionary *)waveforms)[MFHapticsOutcomeConfigKey(outcome)];
    if (![value isKindOfClass:NSNumber.class]) return fallback;

    NSInteger waveform = [(NSNumber *)value integerValue];
    if (waveform < 0 || waveform > 31) return fallback;
    return (uint8_t)waveform;
}

@end
