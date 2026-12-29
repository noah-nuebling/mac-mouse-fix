//
// --------------------------------------------------------------------------
// HIDPPProtocol.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import "HIDPPProtocol.h"

const uint8_t kMFHIDPPReportIDShort = 0x10;
const uint8_t kMFHIDPPReportIDLong = 0x11;
const uint8_t kMFHIDPPRootFeatureIndex = 0x00;
const uint8_t kMFHIDPPErrorFeatureIndex = 0xFF;
const uint8_t kMFHIDPP10ErrorFeatureIndex = 0x8F;
const uint8_t kMFHIDPPDefaultSoftwareID = 0x0A;
const uint16_t kMFHIDPPHapticsFeatureID = 0x19B0;

const uint8_t kMFHIDPPHapticsFunctionGetCapabilities = 0x00;
const uint8_t kMFHIDPPHapticsFunctionGetConfig = 0x10;
const uint8_t kMFHIDPPHapticsFunctionSetConfig = 0x20;
const uint8_t kMFHIDPPHapticsFunctionGetStatus = 0x30;
const uint8_t kMFHIDPPHapticsFunctionPlayWaveform = 0x40;

const uint8_t kMFHIDPPHapticsFlagEnabled = 1 << 0;
const uint8_t kMFHIDPPHapticsFlagPowerSave = 1 << 1;

NSString *MFHapticsOutcomeConfigKey(MFHapticsOutcome outcome) {
    switch (outcome) {
        case MFHapticsOutcomeSpaces: return @"spaces";
        case MFHapticsOutcomeMissionControl: return @"missionControl";
        case MFHapticsOutcomeTwoFingerSwipe: return @"twoFingerSwipe";
        case MFHapticsOutcomeFakeDrag: return @"fakeDrag";
    }
    return @"";
}

@implementation MFHIDPPFrame

- (instancetype)initWithReportID:(uint8_t)reportID
                     deviceIndex:(uint8_t)deviceIndex
                    featureIndex:(uint8_t)featureIndex
                        function:(uint8_t)function
                      softwareID:(uint8_t)softwareID
                         payload:(nullable NSData *)payload {
    self = [super init];
    if (self) {
        _reportID = reportID;
        _deviceIndex = deviceIndex;
        _featureIndex = featureIndex;
        _function = function & 0xF0;
        _softwareID = softwareID & 0x0F;

        NSUInteger payloadLength = reportID == kMFHIDPPReportIDLong ? 16 : 3;
        NSMutableData *padded = [NSMutableData dataWithLength:payloadLength];
        if (payload.length > 0) {
            [padded replaceBytesInRange:NSMakeRange(0, MIN(payload.length, payloadLength))
                              withBytes:payload.bytes
                                 length:MIN(payload.length, payloadLength)];
        }
        _payload = [padded copy];
    }
    return self;
}

+ (nullable instancetype)frameWithWireData:(NSData *)data {
    if (data.length < 4) return nil;

    const uint8_t *bytes = data.bytes;
    uint8_t reportID = bytes[0];
    NSUInteger payloadLength;
    if (reportID == kMFHIDPPReportIDShort) {
        payloadLength = 3;
    } else if (reportID == kMFHIDPPReportIDLong) {
        payloadLength = 16;
    } else {
        return nil;
    }

    if (data.length < 4 + payloadLength) return nil;
    NSData *payload = [data subdataWithRange:NSMakeRange(4, payloadLength)];
    return [[self alloc] initWithReportID:reportID
                              deviceIndex:bytes[1]
                             featureIndex:bytes[2]
                                 function:(uint8_t)(bytes[3] & 0xF0)
                               softwareID:(uint8_t)(bytes[3] & 0x0F)
                                  payload:payload];
}

- (uint8_t)transactionByte {
    return (uint8_t)((self.function & 0xF0) | (self.softwareID & 0x0F));
}

- (NSData *)wireData {
    NSUInteger payloadLength = self.reportID == kMFHIDPPReportIDLong ? 16 : 3;
    NSMutableData *data = [NSMutableData dataWithLength:4 + payloadLength];
    uint8_t *bytes = data.mutableBytes;
    bytes[0] = self.reportID;
    bytes[1] = self.deviceIndex;
    bytes[2] = self.featureIndex;
    bytes[3] = self.transactionByte;
    if (self.payload.length > 0) {
        memcpy(bytes + 4, self.payload.bytes, MIN(self.payload.length, payloadLength));
    }
    return [data copy];
}

- (BOOL)matchesRequest:(MFHIDPPFrame *)request {
    return self.deviceIndex == request.deviceIndex &&
           self.featureIndex == request.featureIndex &&
           self.function == request.function &&
           self.softwareID == request.softwareID &&
           self.softwareID != 0; /// Software ID 0 is reserved for unsolicited notifications.
}

- (BOOL)isErrorReplyForRequest:(MFHIDPPFrame *)request {
    BOOL isFeatureError = self.featureIndex == kMFHIDPPErrorFeatureIndex;
    BOOL isReceiverError = self.reportID == kMFHIDPPReportIDShort &&
                           self.featureIndex == kMFHIDPP10ErrorFeatureIndex;
    if (!isFeatureError && !isReceiverError) return NO;
    if (self.deviceIndex != request.deviceIndex) return NO;
    if (self.transactionByte != request.featureIndex) return NO;
    if (self.payload.length < 2) return NO;
    const uint8_t *payload = self.payload.bytes;
    return payload[0] == request.transactionByte;
}

- (MFHIDPPErrorCode)errorCodeForRequest:(MFHIDPPFrame *)request {
    if (![self isErrorReplyForRequest:request]) return MFHIDPPErrorCodeNone;
    return (MFHIDPPErrorCode)((const uint8_t *)self.payload.bytes)[1];
}

@end

@implementation MFHIDPPProtocol

+ (nullable MFHIDPPFrame *)requestWithDeviceIndex:(uint8_t)deviceIndex
                                     featureIndex:(uint8_t)featureIndex
                                         function:(uint8_t)function
                                          payload:(nullable NSData *)payload
                                       softwareID:(uint8_t)softwareID {
    /// Function IDs occupy the high nibble (`0x00`, `0x10`, ..., `0xF0`). The low nibble is the
    /// software ID.
    if ((function & 0x0F) != 0 || function > 0xF0 || softwareID > 0x0F) return nil;
    return [[MFHIDPPFrame alloc] initWithReportID:kMFHIDPPReportIDLong
                                       deviceIndex:deviceIndex
                                      featureIndex:featureIndex
                                          function:function
                                        softwareID:softwareID
                                           payload:payload];
}

+ (NSData *)rootFeatureLookupPayloadWithFeatureID:(uint16_t)featureID {
    uint8_t bytes[2] = {(uint8_t)(featureID >> 8), (uint8_t)(featureID & 0xFF)};
    return [NSData dataWithBytes:bytes length:sizeof(bytes)];
}

+ (NSData *)hapticsConfigPayloadWithFlags:(uint8_t)flags intensity:(uint8_t)intensity {
    uint8_t bytes[3] = {flags, intensity, 0x00};
    return [NSData dataWithBytes:bytes length:sizeof(bytes)];
}

+ (NSData *)hapticsPlayPayloadWithWaveformID:(uint8_t)waveformID {
    uint8_t byte = waveformID;
    return [NSData dataWithBytes:&byte length:1];
}

+ (NSArray<NSNumber *> *)knownWaveformIDs {
    return @[
        @(MFHapticsWaveformSharpStateChange),
        @(MFHapticsWaveformDampStateChange),
        @(MFHapticsWaveformSharpCollision),
        @(MFHapticsWaveformDampCollision),
        @(MFHapticsWaveformSubtleCollision),
        @(MFHapticsWaveformHappyAlert),
        @(MFHapticsWaveformAngryAlert),
        @(MFHapticsWaveformCompleted),
        @(MFHapticsWaveformSquare),
        @(MFHapticsWaveformWave),
        @(MFHapticsWaveformFirework),
        @(MFHapticsWaveformMad),
        @(MFHapticsWaveformKnock),
        @(MFHapticsWaveformJingle),
        @(MFHapticsWaveformRinging),
        @(MFHapticsWaveformWhisperCollision),
    ];
}

+ (NSInteger)preferredWaveformIDForCapabilityMask:(uint32_t)waveformMask desiredWaveformID:(uint8_t)desiredWaveformID {
    if (waveformMask == 0) return -1;
    if (desiredWaveformID < 32 && (waveformMask & (1u << desiredWaveformID)) != 0) {
        return desiredWaveformID;
    }
    for (NSNumber *number in [self knownWaveformIDs]) {
        uint8_t waveformID = number.unsignedCharValue;
        if ((waveformMask & (1u << waveformID)) != 0) return waveformID;
    }
    for (uint8_t waveformID = 0; waveformID < 32; waveformID++) {
        if ((waveformMask & (1u << waveformID)) != 0) return waveformID;
    }
    return -1;
}

@end

@implementation MFHapticsCapabilities

+ (nullable instancetype)capabilitiesWithPayload:(NSData *)payload {
    if (payload.length < 8) return nil;
    MFHapticsCapabilities *capabilities = [[self alloc] init];
    if (capabilities) {
        capabilities->_rawPayload = [payload copy];
        const uint8_t *bytes = payload.bytes;
        capabilities->_waveformMask = ((uint32_t)bytes[4] << 24) |
                                      ((uint32_t)bytes[5] << 16) |
                                      ((uint32_t)bytes[6] << 8) |
                                      ((uint32_t)bytes[7]);
    }
    return capabilities;
}

- (BOOL)supportsWaveformID:(uint8_t)waveformID {
    if (waveformID >= 32) return NO;
    return (self.waveformMask & (1u << waveformID)) != 0;
}

- (NSArray<NSNumber *> *)advertisedWaveformIDs {
    NSMutableArray<NSNumber *> *result = [NSMutableArray array];
    for (uint8_t waveformID = 0; waveformID < 32; waveformID++) {
        if ([self supportsWaveformID:waveformID]) [result addObject:@(waveformID)];
    }
    return [result copy];
}

@end

@implementation MFHapticsDeviceConfig

+ (nullable instancetype)configWithPayload:(NSData *)payload {
    if (payload.length < 3) return nil;
    const uint8_t *bytes = payload.bytes;
    if (bytes[1] > 100) return nil;
    MFHapticsDeviceConfig *config = [[self alloc] init];
    if (config) {
        config->_flags = bytes[0];
        config->_intensity = bytes[1];
        config->_levelCount = bytes[2] & 0x0F;
        config->_levelStep = bytes[2] >> 4;
    }
    return config;
}

- (uint8_t)flagsBySettingEnabled:(BOOL)enabled {
    uint8_t flags = self.flags;
    if (enabled) {
        flags |= kMFHIDPPHapticsFlagEnabled;
    } else {
        flags &= (uint8_t)~kMFHIDPPHapticsFlagEnabled;
    }
    return flags;
}

- (nullable NSData *)payloadBySettingEnabled:(BOOL)enabled intensity:(uint8_t)intensity {
    if (intensity > 100) return nil;
    uint8_t bytes[3] = {[self flagsBySettingEnabled:enabled], intensity, 0x00};
    return [NSData dataWithBytes:bytes length:sizeof(bytes)];
}

@end

@implementation MFHapticsStatus

+ (nullable instancetype)statusWithPayload:(NSData *)payload {
    if (payload.length < 1) return nil;
    MFHapticsStatus *status = [[self alloc] init];
    if (status) {
        status->_rawStatus = ((const uint8_t *)payload.bytes)[0];
        status->_playbackAllowed = status->_rawStatus == 0;
    }
    return status;
}

@end
