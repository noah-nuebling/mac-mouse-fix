//
// --------------------------------------------------------------------------
// HIDPPProtocol.h
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

/// Pure HID++ 2.0 framing and the MX Master 4 Haptic Feedback feature (`0x19B0`).
/// This file intentionally has no dependency on IOKit or the rest of the app so it can be unit tested
/// against synthetic reports and reused from both the helper and UI code.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern const uint8_t kMFHIDPPReportIDShort;
extern const uint8_t kMFHIDPPReportIDLong;
extern const uint8_t kMFHIDPPRootFeatureIndex;
extern const uint8_t kMFHIDPPErrorFeatureIndex;
extern const uint8_t kMFHIDPP10ErrorFeatureIndex;
extern const uint8_t kMFHIDPPDefaultSoftwareID;
extern const uint16_t kMFHIDPPHapticsFeatureID;

extern const uint8_t kMFHIDPPHapticsFunctionGetCapabilities;
extern const uint8_t kMFHIDPPHapticsFunctionGetConfig;
extern const uint8_t kMFHIDPPHapticsFunctionSetConfig;
extern const uint8_t kMFHIDPPHapticsFunctionGetStatus;
extern const uint8_t kMFHIDPPHapticsFunctionPlayWaveform;

extern const uint8_t kMFHIDPPHapticsFlagEnabled;
extern const uint8_t kMFHIDPPHapticsFlagPowerSave;

typedef NS_ENUM(uint8_t, MFHIDPPErrorCode) {
    MFHIDPPErrorCodeNone = 0x00,
    MFHIDPPErrorCodeUnknown = 0x01,
    MFHIDPPErrorCodeInvalidArgument = 0x02,
    MFHIDPPErrorCodeOutOfRange = 0x03,
    MFHIDPPErrorCodeHardwareError = 0x04,
    MFHIDPPErrorCodeLogitechInternal = 0x05,
    MFHIDPPErrorCodeInvalidFeatureIndex = 0x06,
    MFHIDPPErrorCodeInvalidFunctionID = 0x07,
    MFHIDPPErrorCodeBusy = 0x08,
    MFHIDPPErrorCodeUnsupported = 0x09,
};

/// Firmware waveform IDs advertised by the MX Master 4. The feel descriptions and names come from
/// Solaar's public reverse-engineering and are cross-checked by the protocol docs in `Haptics.md`.
typedef NS_ENUM(uint8_t, MFHapticsWaveform) {
    MFHapticsWaveformSharpStateChange = 0x00,
    MFHapticsWaveformDampStateChange = 0x01,
    MFHapticsWaveformSharpCollision = 0x02,
    MFHapticsWaveformDampCollision = 0x03,
    MFHapticsWaveformSubtleCollision = 0x04,
    MFHapticsWaveformHappyAlert = 0x05,
    MFHapticsWaveformAngryAlert = 0x06,
    MFHapticsWaveformCompleted = 0x07,
    MFHapticsWaveformSquare = 0x08,
    MFHapticsWaveformWave = 0x09,
    MFHapticsWaveformFirework = 0x0A,
    MFHapticsWaveformMad = 0x0B,
    MFHapticsWaveformKnock = 0x0C,
    MFHapticsWaveformJingle = 0x0D,
    MFHapticsWaveformRinging = 0x0E,
    MFHapticsWaveformWhisperCollision = 0x1B,
};

typedef NS_ENUM(NSInteger, MFHapticsOutcome) {
    MFHapticsOutcomeSpaces = 0,
    MFHapticsOutcomeMissionControl = 1,
    MFHapticsOutcomeTwoFingerSwipe = 2,
    MFHapticsOutcomeFakeDrag = 3,
};

/// Returns the key below `Haptics.gestures` used to enable haptics for an outcome.
FOUNDATION_EXPORT NSString *MFHapticsOutcomeConfigKey(MFHapticsOutcome outcome);

/// One parsed HID++ 2.0 report. `payload` is normalised to 3 bytes for short reports and 16 bytes for
/// long reports so callers can inspect fixed offsets without bounds checks. `function` holds the
/// function ID byte (the high nibble of the transaction byte, e.g. `0x00`, `0x10`, ..., `0xF0`);
/// `softwareID` holds the low nibble.
@interface MFHIDPPFrame : NSObject

@property(nonatomic, readonly) uint8_t reportID;
@property(nonatomic, readonly) uint8_t deviceIndex;
@property(nonatomic, readonly) uint8_t featureIndex;
@property(nonatomic, readonly) uint8_t function;
@property(nonatomic, readonly) uint8_t softwareID;
@property(nonatomic, readonly) NSData *payload;
/// The function/software-id byte exactly as it appears on the wire.
@property(nonatomic, readonly) uint8_t transactionByte;

+ (nullable instancetype)frameWithWireData:(NSData *)data;
- (instancetype)initWithReportID:(uint8_t)reportID
                     deviceIndex:(uint8_t)deviceIndex
                    featureIndex:(uint8_t)featureIndex
                        function:(uint8_t)function
                      softwareID:(uint8_t)softwareID
                         payload:(nullable NSData *)payload;

- (NSData *)wireData;
/// True when this frame is a successful reply to `request` (same header).
- (BOOL)matchesRequest:(MFHIDPPFrame *)request;
/// True for both HID++ 2.0 (`featureIndex == 0xFF`) and receiver/HID++ 1.0 (`0x8F`) error replies.
- (BOOL)isErrorReplyForRequest:(MFHIDPPFrame *)request;
/// Valid only when `isErrorReplyForRequest:` is true.
- (MFHIDPPErrorCode)errorCodeForRequest:(MFHIDPPFrame *)request;

@end

@interface MFHIDPPProtocol : NSObject

/// Build a HID++ 2.0 request. By default the long report (`0x11`) is used because some transports,
/// including MX Master 4 over Bluetooth, only declare the 20-byte report.
+ (nullable MFHIDPPFrame *)requestWithDeviceIndex:(uint8_t)deviceIndex
                                     featureIndex:(uint8_t)featureIndex
                                         function:(uint8_t)function
                                          payload:(nullable NSData *)payload
                                       softwareID:(uint8_t)softwareID;

+ (NSData *)rootFeatureLookupPayloadWithFeatureID:(uint16_t)featureID;
+ (NSData *)hapticsConfigPayloadWithFlags:(uint8_t)flags intensity:(uint8_t)intensity;
+ (NSData *)hapticsPlayPayloadWithWaveformID:(uint8_t)waveformID;

/// Known MX Master 4 waveform IDs in ascending order (including `WHISPER_COLLISION` = `0x1B`).
+ (NSArray<NSNumber *> *)knownWaveformIDs;
/// Pick the requested waveform if the device advertises it, otherwise a supported known waveform.
/// Returns `-1` if the mask contains no usable waveform.
+ (NSInteger)preferredWaveformIDForCapabilityMask:(uint32_t)waveformMask desiredWaveformID:(uint8_t)desiredWaveformID;

@end

@interface MFHapticsCapabilities : NSObject

@property(nonatomic, readonly) NSData *rawPayload;
/// Big-endian u32 found in payload bytes 4..7 of function `0x00` (getCapabilities).
@property(nonatomic, readonly) uint32_t waveformMask;

+ (nullable instancetype)capabilitiesWithPayload:(NSData *)payload;
- (BOOL)supportsWaveformID:(uint8_t)waveformID;
- (NSArray<NSNumber *> *)advertisedWaveformIDs;

@end

@interface MFHapticsDeviceConfig : NSObject

@property(nonatomic, readonly) uint8_t flags;
@property(nonatomic, readonly) uint8_t intensity;
@property(nonatomic, readonly) uint8_t levelStep;
@property(nonatomic, readonly) uint8_t levelCount;

+ (nullable instancetype)configWithPayload:(NSData *)payload;
- (uint8_t)flagsBySettingEnabled:(BOOL)enabled;
/// Builds the 3-byte function `0x20` (setConfig) payload while preserving every flag other than the
/// enabled bit. Returns nil if `intensity` is outside `0...100`.
- (nullable NSData *)payloadBySettingEnabled:(BOOL)enabled intensity:(uint8_t)intensity;

@end

@interface MFHapticsStatus : NSObject

@property(nonatomic, readonly) uint8_t rawStatus;
@property(nonatomic, readonly) BOOL playbackAllowed;

+ (nullable instancetype)statusWithPayload:(NSData *)payload;

@end

NS_ASSUME_NONNULL_END
