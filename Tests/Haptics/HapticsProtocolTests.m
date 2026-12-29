//
// --------------------------------------------------------------------------
// HapticsProtocolTests.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//
// Standalone protocol tests. From the repository root:
//   clang -fobjc-arc -fmodules -framework Foundation -IShared/Haptics \
//     Tests/Haptics/HapticsProtocolTests.m Shared/Haptics/HIDPPProtocol.m \
//     -o /tmp/HapticsProtocolTests && /tmp/HapticsProtocolTests
//

#import <Foundation/Foundation.h>
#import "HIDPPProtocol.h"

static int _failures = 0;

#define check(condition, format, ...) do { \
    if (!(condition)) { \
        _failures++; \
        fprintf(stderr, "FAIL %s:%d: " format "\n", __FILE__, __LINE__, ##__VA_ARGS__); \
    } \
} while (0)

static NSData *dataWithBytes(const uint8_t *bytes, NSUInteger length) {
    return [NSData dataWithBytes:bytes length:length];
}

static void testRequestFraming(void) {
    NSData *payload = [MFHIDPPProtocol rootFeatureLookupPayloadWithFeatureID:kMFHIDPPHapticsFeatureID];
    check(payload.length == 2, "Root lookup payload should contain two bytes");
    const uint8_t *payloadBytes = payload.bytes;
    check(payloadBytes[0] == 0x19 && payloadBytes[1] == 0xB0, "Root lookup payload should be a big-endian feature ID");

    MFHIDPPFrame *request = [MFHIDPPProtocol requestWithDeviceIndex:0xFF
                                                       featureIndex:kMFHIDPPRootFeatureIndex
                                                           function:kMFHIDPPHapticsFunctionGetCapabilities
                                                            payload:nil
                                                         softwareID:kMFHIDPPDefaultSoftwareID];
    check(request != nil, "A valid getCapabilities request should build");
    NSData *wire = request.wireData;
    check(wire.length == 20, "The default request should use the 20-byte long report");
    const uint8_t *wireBytes = wire.bytes;
    check(wireBytes[0] == kMFHIDPPReportIDLong, "Long report ID should be 0x11");
    check(wireBytes[1] == 0xFF, "Direct/BLE device index should be preserved");
    check(wireBytes[2] == 0x00, "Root feature index should be 0x00");
    check(wireBytes[3] == 0x0A, "Function 0x00 with software ID 0x0A should encode transaction byte 0x0A");

    MFHIDPPFrame *parsed = [MFHIDPPFrame frameWithWireData:wire];
    check(parsed != nil, "The wire request should parse");
    check(parsed.reportID == request.reportID, "Parsed report ID should round-trip");
    check(parsed.deviceIndex == request.deviceIndex, "Parsed device index should round-trip");
    check(parsed.featureIndex == request.featureIndex, "Parsed feature index should round-trip");
    check(parsed.function == request.function, "Parsed function should round-trip");
    check(parsed.softwareID == request.softwareID, "Parsed software ID should round-trip");
    check(parsed.payload.length == 16, "Long-report payload should be normalized to 16 bytes");

    check([MFHIDPPProtocol requestWithDeviceIndex:0xFF featureIndex:0 function:0x11 payload:nil softwareID:0x0A] == nil,
          "A function with a non-zero low nibble should be rejected");
    check([MFHIDPPProtocol requestWithDeviceIndex:0xFF featureIndex:0 function:0x00 payload:nil softwareID:0x10] == nil,
          "A software ID above 0x0F should be rejected");
}

static void testSuccessMatching(void) {
    MFHIDPPFrame *request = [MFHIDPPProtocol requestWithDeviceIndex:0x01
                                                       featureIndex:0x0B
                                                           function:kMFHIDPPHapticsFunctionGetConfig
                                                            payload:nil
                                                         softwareID:kMFHIDPPDefaultSoftwareID];
    const uint8_t replyBytes[] = {
        0x11, 0x01, 0x0B, 0x1A, 0x01, 0x32, 0x21, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    };
    MFHIDPPFrame *reply = [MFHIDPPFrame frameWithWireData:dataWithBytes(replyBytes, sizeof(replyBytes))];
    check(reply != nil, "A get-config reply should parse");
    check([reply matchesRequest:request], "A reply with the same header should match");
    check(![reply isErrorReplyForRequest:request], "A normal reply should not be an error reply");

    const uint8_t notificationBytes[] = {
        0x11, 0x01, 0x0B, 0x00, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    };
    MFHIDPPFrame *notification = [MFHIDPPFrame frameWithWireData:dataWithBytes(notificationBytes, sizeof(notificationBytes))];
    check(notification != nil && ![notification matchesRequest:request],
          "Software ID 0 notifications must not match a request");
}

static void testErrorReplies(void) {
    MFHIDPPFrame *request = [MFHIDPPProtocol requestWithDeviceIndex:0x01
                                                       featureIndex:0x0B
                                                           function:kMFHIDPPHapticsFunctionGetConfig
                                                            payload:nil
                                                         softwareID:kMFHIDPPDefaultSoftwareID];

    /// HID++ 2.0 error: feature byte 0xFF, transaction byte carries request.featureIndex,
    /// payload[0] carries request.transactionByte, payload[1] carries the error code.
    const uint8_t featureErrorBytes[] = {
        0x11, 0x01, 0xFF, 0x0B, 0x1A, 0x07, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    };
    MFHIDPPFrame *featureError = [MFHIDPPFrame frameWithWireData:dataWithBytes(featureErrorBytes, sizeof(featureErrorBytes))];
    check(featureError != nil, "A feature error reply should parse");
    check([featureError isErrorReplyForRequest:request], "The feature error should match its request");
    check([featureError errorCodeForRequest:request] == MFHIDPPErrorCodeInvalidFunctionID,
          "Error code 0x07 should decode as invalid function ID");

    /// HID++ 1.0/receiver error in a short report.
    const uint8_t receiverErrorBytes[] = {0x10, 0x01, 0x8F, 0x0B, 0x1A, 0x01, 0};
    MFHIDPPFrame *receiverError = [MFHIDPPFrame frameWithWireData:dataWithBytes(receiverErrorBytes, sizeof(receiverErrorBytes))];
    check(receiverError != nil, "A receiver error reply should parse");
    check([receiverError isErrorReplyForRequest:request], "The receiver error should match its request");
    check([receiverError errorCodeForRequest:request] == MFHIDPPErrorCodeUnknown,
          "Receiver error code 0x01 should decode as unknown");

    const uint8_t unrelatedErrorBytes[] = {
        0x11, 0x01, 0xFF, 0x0C, 0x1A, 0x07, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    };
    MFHIDPPFrame *unrelatedError = [MFHIDPPFrame frameWithWireData:dataWithBytes(unrelatedErrorBytes, sizeof(unrelatedErrorBytes))];
    check(![unrelatedError isErrorReplyForRequest:request], "An error naming another feature index should not match");
}

static void testCapabilitiesParsing(void) {
    /// Cross-checked example capability reply from the MX Master 4 protocol notes.
    const uint8_t capabilitiesBytes[] = {0x00, 0x01, 0x00, 0x3C, 0x08, 0x00, 0x7F, 0xFF};
    NSData *payload = dataWithBytes(capabilitiesBytes, sizeof(capabilitiesBytes));
    MFHapticsCapabilities *capabilities = [MFHapticsCapabilities capabilitiesWithPayload:payload];
    check(capabilities != nil, "An 8-byte capabilities payload should parse");
    check(capabilities.waveformMask == 0x08007FFF, "Waveform mask should be the big-endian u32 in bytes 4..7, got 0x%08x", capabilities.waveformMask);
    check([capabilities supportsWaveformID:0x00] && [capabilities supportsWaveformID:0x0E] && [capabilities supportsWaveformID:0x1B],
          "Bits 0, 14, and 27 should be advertised");
    check(![capabilities supportsWaveformID:0x0F] && ![capabilities supportsWaveformID:0x1C],
          "Bits 15 and 28 should not be advertised");

    NSArray<NSNumber *> *advertised = capabilities.advertisedWaveformIDs;
    check(advertised.count == 16, "The example mask should advertise 16 waveforms");

    NSInteger preferred = [MFHIDPPProtocol preferredWaveformIDForCapabilityMask:0x08007FFF desiredWaveformID:0x0E];
    check(preferred == 0x0E, "A supported desired waveform should be selected");
    preferred = [MFHIDPPProtocol preferredWaveformIDForCapabilityMask:0x08007FFF desiredWaveformID:0x0F];
    check(preferred == 0x00, "An unsupported desired waveform should fall back to the first known waveform");
    preferred = [MFHIDPPProtocol preferredWaveformIDForCapabilityMask:0x80000000 desiredWaveformID:0x1F];
    check(preferred == 0x1F, "An advertised unknown waveform should still be usable");
    check([MFHIDPPProtocol preferredWaveformIDForCapabilityMask:0 desiredWaveformID:0] == -1,
          "An empty capability mask should report no usable waveform");
}

static void testConfigParsingAndPreservation(void) {
    const uint8_t configBytes[] = {0x07, 0x42, 0x21};
    MFHapticsDeviceConfig *config = [MFHapticsDeviceConfig configWithPayload:dataWithBytes(configBytes, sizeof(configBytes))];
    check(config != nil, "A three-byte config payload should parse");
    check(config.flags == 0x07, "All flag bits should be preserved");
    check(config.intensity == 0x42, "Intensity byte should parse");
    check(config.levelStep == 0x02 && config.levelCount == 0x01, "Level step/count nibbles should parse");

    NSData *disabled = [config payloadBySettingEnabled:NO intensity:50];
    check(disabled.length == 3, "setConfig payload should have three bytes");
    const uint8_t *disabledBytes = disabled.bytes;
    check(disabledBytes[0] == 0x06, "Only the enabled bit should be cleared; unknown and power-save flags stay set");
    check(disabledBytes[1] == 50 && disabledBytes[2] == 0x00, "setConfig payload should carry the requested intensity and a zero byte");

    NSData *enabled = [config payloadBySettingEnabled:YES intensity:100];
    const uint8_t *enabledBytes = enabled.bytes;
    check(enabledBytes[0] == 0x07 && enabledBytes[1] == 100, "Enabling should preserve flags and set intensity");

    check([config payloadBySettingEnabled:YES intensity:101] == nil, "Intensity above 100 should be rejected");
    const uint8_t invalidConfigBytes[] = {0x00, 101, 0x00};
    check([MFHapticsDeviceConfig configWithPayload:dataWithBytes(invalidConfigBytes, sizeof(invalidConfigBytes))] == nil,
          "An intensity above 100 should invalidate a config reply");
}

static void testStatusAndOutcomeKeys(void) {
    const uint8_t readyBytes[] = {0x00, 0x12};
    MFHapticsStatus *ready = [MFHapticsStatus statusWithPayload:dataWithBytes(readyBytes, sizeof(readyBytes))];
    check(ready != nil && ready.playbackAllowed, "Status 0 should allow playback");
    const uint8_t busyBytes[] = {0x12};
    MFHapticsStatus *busy = [MFHapticsStatus statusWithPayload:dataWithBytes(busyBytes, sizeof(busyBytes))];
    check(busy != nil && !busy.playbackAllowed, "Nonzero status should refuse playback");

    check([MFHapticsOutcomeConfigKey(MFHapticsOutcomeSpaces) isEqualToString:@"spaces"], "Spaces config key");
    check([MFHapticsOutcomeConfigKey(MFHapticsOutcomeMissionControl) isEqualToString:@"missionControl"], "Mission Control config key");
    check([MFHapticsOutcomeConfigKey(MFHapticsOutcomeTwoFingerSwipe) isEqualToString:@"twoFingerSwipe"], "Two-finger swipe config key");
    check([MFHapticsOutcomeConfigKey(MFHapticsOutcomeFakeDrag) isEqualToString:@"fakeDrag"], "Fake drag config key");
}

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        testRequestFraming();
        testSuccessMatching();
        testErrorReplies();
        testCapabilitiesParsing();
        testConfigParsingAndPreservation();
        testStatusAndOutcomeKeys();
    }

    if (_failures != 0) {
        fprintf(stderr, "Haptics protocol tests failed: %d\n", _failures);
        return 1;
    }
    printf("Haptics protocol tests passed\n");
    return 0;
}
