//
// --------------------------------------------------------------------------
// HapticsController.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import "HapticsController.h"
#import "HapticsConfig.h"
#import "Config.h"
#import "Threads.h"
#import "Logging.h"
#import "MFMessagePort.h"
#import "Mac_Mouse_Fix_Helper-Swift.h"

#import <IOKit/hid/IOHIDManager.h>
#import <IOKit/hid/IOHIDDevice.h>
#import <IOKit/hid/IOHIDKeys.h>
#import <IOKit/hid/IOHIDLib.h>
#import <IOKit/hidsystem/IOHIDLib.h>
#import <mach/mach.h>

static void MFHapticsDeviceMatchingCallback(void *context, IOReturn result, void *sender, IOHIDDeviceRef device);
static void MFHapticsDeviceRemovalCallback(void *context, IOReturn result, void *sender, IOHIDDeviceRef device);
static void MFHapticsInputReportCallback(void *context, IOReturn result, void *sender, IOHIDReportType reportType, uint32_t reportID, uint8_t *report, CFIndex reportLength);

static const NSTimeInterval kMFHapticsRequestTimeout = 0.45;
static const NSUInteger kMFHapticsRequestRetries = 1;
/// Drop triggers that could no longer be played close to the gesture.
///     This bounds the delay after which a queued gesture trigger is discarded (e.g. while the
///     worker is still probing a newly reconnected device).
static const NSTimeInterval kMFHapticsTriggerMaxAge = 0.75;
static const uint16_t kMFLogitechVendorID = 0x046D;
static const uint16_t kMFMXMaster4ProductID = 0xB042;

@interface MFHIDPPDevice : NSObject
@property(nonatomic, readonly) IOHIDDeviceRef device;
@property(nonatomic, readonly) NSString *identifier;
@property(nonatomic, readonly) NSArray<NSNumber *> *probeSlots;
@property(nonatomic) NSUInteger nextProbeSlotIndex;
@property(nonatomic) uint8_t deviceIndex;
@property(nonatomic) uint8_t featureIndex;
@property(nonatomic) BOOL ready;
/// Whether this connection was successfully opened with IOKit.
@property(nonatomic) BOOL opened;
/// Whether MMF has written haptic config to this device during this connection.
///     We deliberately leave the firmware config untouched while MMF haptics are disabled, so the
///     device keeps whatever the user configured in Logi Options+.
@property(nonatomic) BOOL wroteConfig;
/// Set when a device can become/be the active device and its config may be stale.
@property(nonatomic) BOOL needsConfigSync;
@property(nonatomic, strong, nullable) MFHapticsCapabilities *capabilities;
@property(nonatomic, strong, nullable) MFHapticsDeviceConfig *deviceConfig;
@property(nonatomic) uint8_t *inputReportBuffer;
@end

@implementation MFHIDPPDevice

- (instancetype)initWithIOHIDDevice:(IOHIDDeviceRef)device identifier:(NSString *)identifier probeSlots:(NSArray<NSNumber *> *)probeSlots {
    self = [super init];
    if (self) {
        _device = device;
        CFRetain(_device);
        _identifier = [identifier copy];
        _probeSlots = [probeSlots copy];
        _deviceIndex = 0xFF;
        _featureIndex = 0;
        _inputReportBuffer = calloc(1, 64);
    }
    return self;
}

- (void)dealloc {
    if (_inputReportBuffer != NULL) {
        free(_inputReportBuffer);
    }
    if (_device != NULL) {
        CFRelease(_device);
    }
}

@end

@interface MFHIDPPPendingRequest : NSObject
@property(nonatomic, strong) MFHIDPPDevice *device;
@property(nonatomic, strong) MFHIDPPFrame *request;
@property(nonatomic, strong) NSTimer *timeoutTimer;
@property(nonatomic) NSUInteger retriesRemaining;
@property(nonatomic, copy) void (^completion)(MFHIDPPFrame * _Nullable response, MFHIDPPErrorCode errorCode, BOOL timedOut);
@end

@implementation MFHIDPPPendingRequest
@end

@implementation HapticsController {
    NSLock *_lock;
    BOOL _started;
    BOOL _hasSupportedDevice;
    CFRunLoopRef _workerRunLoop;

    // Cross-thread pending inputs. Everything here is protected by `_lock`.
    NSUInteger _pendingSettingsGeneration;
    NSUInteger _consumedSettingsGeneration;
    BOOL _pendingEnabled;
    uint8_t _pendingIntensity;
    uint8_t _pendingWaveformID;
    BOOL _hasPendingTrigger;
    uint8_t _pendingTriggerWaveformID;
    NSTimeInterval _pendingTriggerTimestamp;

    // Worker-thread-only state.
    IOHIDManagerRef _manager;
    NSMutableArray<MFHIDPPDevice *> *_devices;
    NSMutableArray<MFHIDPPDevice *> *_probeQueue;
    MFHIDPPDevice *_activeDevice;
    MFHIDPPPendingRequest *_pendingRequest;
    NSTimer *_permissionRetryTimer;
    BOOL _requestedListenEventAccess;
}

static HapticsController *_shared;

#pragma mark - Lifecycle

+ (void)load_Manual {
    if (_shared != nil) return;
    _shared = [[HapticsController alloc] init];
    if (_shared == nil) return;

    /// Seed the worker with the config that was loaded before we started.
    [_shared updatePendingSettingsEnabled:[HapticsConfig enabled]
                                intensity:[HapticsConfig intensity]
                                 waveform:[HapticsConfig waveformID]];
    [_shared startWorker];
}

+ (void)configDidChange {
    assertRunLoop(configRunLoop());
    HapticsController *controller = _shared;
    if (controller == nil || !controller->_started) return;

    [controller updatePendingSettingsEnabled:[HapticsConfig enabled]
                                  intensity:[HapticsConfig intensity]
                                   waveform:[HapticsConfig waveformID]];
}

+ (void)triggerOutcome:(MFHapticsOutcome)outcome {
    assertRunLoop(configRunLoop());

    HapticsController *controller = _shared;
    if (controller == nil || !controller->_started) return;
    if (![HapticsConfig shouldTriggerOutcome:outcome]) return;

    [controller enqueueTriggerWithWaveformID:[HapticsConfig waveformIDForOutcome:outcome]];
}

+ (BOOL)hasSupportedDevice {
    HapticsController *controller = _shared;
    if (controller == nil) return NO;

    [controller->_lock lock];
    BOOL hasSupportedDevice = controller->_hasSupportedDevice;
    [controller->_lock unlock];
    return hasSupportedDevice;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock = [[NSLock alloc] init];
        _devices = [NSMutableArray array];
        _probeQueue = [NSMutableArray array];
        _pendingEnabled = NO;
        _pendingIntensity = 50;
        _pendingWaveformID = MFHapticsWaveformSharpStateChange;
        _pendingSettingsGeneration = 0;
        _consumedSettingsGeneration = 0;
    }
    return self;
}

- (void)startWorker {
    [_lock lock];
    _started = YES;
    [_lock unlock];

    NSThread *worker = [[NSThread alloc] initWithTarget:self selector:@selector(workerThreadMain) object:nil];
    worker.name = @"com.nuebling.mac-mouse-fix.haptics-hidpp";
    worker.qualityOfService = NSQualityOfServiceUserInitiated;
    [worker start];
}

- (void)updatePendingSettingsEnabled:(BOOL)enabled intensity:(uint8_t)intensity waveform:(uint8_t)waveform {
    [_lock lock];
    _pendingEnabled = enabled;
    _pendingIntensity = MIN((uint8_t)100, intensity);
    _pendingWaveformID = waveform;
    _pendingSettingsGeneration += 1;
    [_lock unlock];
    [self wakeWorker];
}

- (void)enqueueTriggerWithWaveformID:(uint8_t)waveformID {
    [_lock lock];
    /// Only the most recent trigger is kept. Gestures cannot meaningfully repeat faster than the HID
    /// round trip, and dropping stale haptics is better than vibrating seconds after a gesture.
    _hasPendingTrigger = YES;
    _pendingTriggerWaveformID = waveformID;
    _pendingTriggerTimestamp = [[NSProcessInfo processInfo] systemUptime];
    [_lock unlock];
    [self wakeWorker];
}

#pragma mark - Worker signaling

- (void)wakeWorker {
    CFRunLoopRef runLoop = NULL;
    [_lock lock];
    runLoop = _workerRunLoop;
    [_lock unlock];
    if (runLoop == NULL) return;

    CFRunLoopPerformBlock(runLoop, kCFRunLoopDefaultMode, ^{
        [self processPendingWork];
    });
    CFRunLoopWakeUp(runLoop);
}

- (void)workerThreadMain {
    @autoreleasepool {
        CFRunLoopRef runLoop = CFRunLoopGetCurrent();
        [_lock lock];
        _workerRunLoop = runLoop;
        [_lock unlock];

        /// Keep the run loop alive even if the HID manager could not be created/opened.
        CFRunLoopSourceRef emptySource = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &(CFRunLoopSourceContext){0});
        if (emptySource != NULL) {
            CFRunLoopAddSource(runLoop, emptySource, kCFRunLoopCommonModes);
            CFRelease(emptySource);
        }

        [self setUpHIDManager];

        /// Process any settings or trigger that arrived while the thread was starting.
        [self processPendingWork];

        CFRunLoopRun();
    }
}

#pragma mark - Support state

- (void)setSupportedDeviceConnected:(BOOL)supported {
    [_lock lock];
    BOOL changed = _hasSupportedDevice != supported;
    _hasSupportedDevice = supported;
    [_lock unlock];

    if (!changed) return;

    DDLogInfo("Haptics: Supported haptics device %@. Notifying mainApp", supported ? @"connected" : @"disconnected");
    [MFMessagePort sendMessage:@"hapticsSupportChanged" withPayload:@(supported) waitForReply:NO];
    mfrun(CFRunLoopGetMain(), ^{
        [MenuBarItem hapticsSupportDidChange:supported];
    });
}

- (void)updateSupportedDeviceStateAfterRemoval {
    BOOL supported = NO;
    for (MFHIDPPDevice *device in _devices) {
        if (device.ready && device.capabilities.waveformMask != 0) {
            supported = YES;
            break;
        }
    }
    [self setSupportedDeviceConnected:supported];
}

#pragma mark - Settings snapshots

- (BOOL)snapshotUnconsumedSettingsEnabled:(BOOL *)enabled intensity:(uint8_t *)intensity waveform:(uint8_t *)waveform generation:(NSUInteger *)generation consume:(BOOL)consume {
    [_lock lock];
    BOOL hasUnconsumedSettings = _pendingSettingsGeneration != _consumedSettingsGeneration;
    if (enabled) *enabled = _pendingEnabled;
    if (intensity) *intensity = _pendingIntensity;
    if (waveform) *waveform = _pendingWaveformID;
    if (generation) *generation = _pendingSettingsGeneration;
    if (hasUnconsumedSettings && consume) _consumedSettingsGeneration = _pendingSettingsGeneration;
    [_lock unlock];
    return hasUnconsumedSettings;
}

- (void)markSettingsConsumedThroughGeneration:(NSUInteger)generation {
    [_lock lock];
    if (generation > _consumedSettingsGeneration) {
        _consumedSettingsGeneration = generation;
    }
    [_lock unlock];
}

- (BOOL)takePendingTriggerWaveformID:(uint8_t *)waveformID {
    [_lock lock];
    if (!_hasPendingTrigger) {
        [_lock unlock];
        return NO;
    }

    NSTimeInterval age = [[NSProcessInfo processInfo] systemUptime] - _pendingTriggerTimestamp;
    BOOL isFresh = age <= kMFHapticsTriggerMaxAge;
    _hasPendingTrigger = NO;
    if (isFresh && waveformID) *waveformID = _pendingTriggerWaveformID;
    [_lock unlock];

    if (!isFresh) {
        DDLogDebug("Haptics: Dropping trigger which became stale after %.2fs", age);
        return NO;
    }
    return YES;
}

- (void)clearPendingTrigger {
    [_lock lock];
    _hasPendingTrigger = NO;
    [_lock unlock];
}

#pragma mark - IOKit setup and matching

- (void)tearDownHIDManager {
    if (_manager == NULL) return;
    IOHIDManagerUnscheduleFromRunLoop(_manager, CFRunLoopGetCurrent(), kCFRunLoopCommonModes);
    IOHIDManagerClose(_manager, kIOHIDOptionsTypeNone);
    CFRelease(_manager);
    _manager = NULL;
}

- (BOOL)deviceListContainsMXMaster4 {
    if (_manager == NULL) return NO;
    NSSet *devices = (__bridge_transfer NSSet *)IOHIDManagerCopyDevices(_manager);
    for (id object in devices) {
        IOHIDDeviceRef device = (__bridge IOHIDDeviceRef)object;
        if (MFFourCCFromProperty(device, CFSTR(kIOHIDProductIDKey)) == kMFMXMaster4ProductID) {
            return YES;
        }
    }
    return NO;
}

- (void)invalidatePermissionRetryTimer {
    [_permissionRetryTimer invalidate];
    _permissionRetryTimer = nil;
}

- (void)startPermissionRetryTimer {
    if (_permissionRetryTimer != nil) return;
    __weak typeof(self) weakSelf = self;
    _permissionRetryTimer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
        HapticsController *strongSelf = weakSelf;
        if (strongSelf == nil) {
            [timer invalidate];
            return;
        }
        IOHIDAccessType access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent);
        if (access == kIOHIDAccessTypeGranted) {
            DDLogInfo("Haptics: Input Monitoring permission granted; retrying HID++ worker setup");
            [strongSelf invalidatePermissionRetryTimer];
            [strongSelf setUpHIDManager];
            return;
        }

        /// Only ask for Input Monitoring when an MX Master 4 is actually connected. This keeps the
        /// existing experience unchanged for users with unsupported mice.
        if (access == kIOHIDAccessTypeUnknown && !strongSelf->_requestedListenEventAccess && [strongSelf deviceListContainsMXMaster4]) {
            strongSelf->_requestedListenEventAccess = YES;
            DDLogInfo("Haptics: Requesting Input Monitoring permission for MX Master 4 haptics");
            IOHIDRequestAccess(kIOHIDRequestTypeListenEvent);
        }
    }];
    [[NSRunLoop currentRunLoop] addTimer:_permissionRetryTimer forMode:NSDefaultRunLoopMode];
}

- (void)setUpHIDManager {
    [self tearDownHIDManager];
    _manager = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDManagerOptionNone);
    if (_manager == NULL) {
        DDLogError("Haptics: Could not create IOHIDManager");
        return;
    }

    NSDictionary *matching = @{@(kIOHIDVendorIDKey): @(kMFLogitechVendorID)};
    IOHIDManagerSetDeviceMatching(_manager, (__bridge CFDictionaryRef)matching);
    IOHIDManagerRegisterDeviceMatchingCallback(_manager, &MFHapticsDeviceMatchingCallback, (__bridge void *)self);
    IOHIDManagerRegisterDeviceRemovalCallback(_manager, &MFHapticsDeviceRemovalCallback, (__bridge void *)self);
    IOHIDManagerScheduleWithRunLoop(_manager, CFRunLoopGetCurrent(), kCFRunLoopCommonModes);

    IOReturn result = IOHIDManagerOpen(_manager, kIOHIDOptionsTypeNone);
    if (result != kIOReturnSuccess) {
        DDLogError("Haptics: IOHIDManagerOpen failed: 0x%08x (%s). Input Monitoring permission may be missing.", result, mach_error_string(result));
        if (result == kIOReturnNotPermitted || result == kIOReturnNotPrivileged) {
            /// HID++ needs Input Monitoring permission. Only prompt/poll when an MX Master 4 is
            /// connected so users with unsupported mice keep the existing experience.
            if ([self deviceListContainsMXMaster4]) {
                if (IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeUnknown &&
                    !_requestedListenEventAccess) {
                    _requestedListenEventAccess = YES;
                    DDLogInfo("Haptics: Requesting Input Monitoring permission for MX Master 4 haptics");
                    IOHIDRequestAccess(kIOHIDRequestTypeListenEvent);
                }
                [self startPermissionRetryTimer];
            } else {
                DDLogInfo("Haptics: Input Monitoring not granted; no direct MX Master 4 detected. Grant Input Monitoring to Mac Mouse Fix Helper to enable haptics over a receiver and restart the app.");
            }
        }
        return;
    }

    [self invalidatePermissionRetryTimer];
    DDLogInfo("Haptics: HID++ worker started");
}

static uint32_t MFFourCCFromProperty(IOHIDDeviceRef device, CFStringRef key) {
    CFTypeRef value = IOHIDDeviceGetProperty(device, key);
    if (value == NULL || CFGetTypeID(value) != CFNumberGetTypeID()) return 0;
    int32_t number = 0;
    CFNumberGetValue((CFNumberRef)value, kCFNumberSInt32Type, &number);
    return (uint32_t)number;
}

static BOOL MFDeviceLooksLikeHIDPPVendorInterface(IOHIDDeviceRef device) {
    uint32_t primaryUsagePage = MFFourCCFromProperty(device, CFSTR(kIOHIDPrimaryUsagePageKey));
    uint32_t productID = MFFourCCFromProperty(device, CFSTR(kIOHIDProductIDKey));

    /// HID++ long reports use report ID 0x11. The MX Master 4's BLE interface is special:
    /// macOS bridges the standard mouse and the vendor HID++ collection into one IOHIDDevice, so
    /// its primary usage page is a mouse even though the report descriptor contains the vendor
    /// collection and the 20-byte HID++ report. (Verified behavior reported by `mx-haptics`; the
    /// Root feature lookup remains the authoritative check.)
    BOOL looksLikeMXMaster4 = productID == kMFMXMaster4ProductID;
    BOOL isVendorPrimaryUsage = primaryUsagePage >= 0xFF00;
    if (!looksLikeMXMaster4 && !isVendorPrimaryUsage) return NO;

    CFTypeRef descriptorRef = IOHIDDeviceGetProperty(device, CFSTR(kIOHIDReportDescriptorKey));
    if (descriptorRef != NULL && CFGetTypeID(descriptorRef) == CFDataGetTypeID()) {
        CFDataRef descriptor = (CFDataRef)descriptorRef;
        const uint8_t *bytes = CFDataGetBytePtr(descriptor);
        CFIndex length = CFDataGetLength(descriptor);
        BOOL foundLongReport = NO;
        for (CFIndex i = 0; i + 1 < length; i++) {
            if (bytes[i] == 0x85 && bytes[i + 1] == kMFHIDPPReportIDLong) {
                foundLongReport = YES;
                break;
            }
        }
        if (!foundLongReport) return NO;
    }
    return YES;
}

static NSString *MFDeviceDebugName(IOHIDDeviceRef device) {
    CFTypeRef product = IOHIDDeviceGetProperty(device, CFSTR(kIOHIDProductKey));
    CFTypeRef transport = IOHIDDeviceGetProperty(device, CFSTR(kIOHIDTransportKey));
    NSString *productString = (product != NULL && CFGetTypeID(product) == CFStringGetTypeID()) ? (__bridge NSString *)product : @"?";
    NSString *transportString = (transport != NULL && CFGetTypeID(transport) == CFStringGetTypeID()) ? (__bridge NSString *)transport : @"?";
    return [NSString stringWithFormat:@"%@ [%@]", productString, transportString];
}

- (void)handleDeviceMatching:(IOHIDDeviceRef)device {
    if (!MFDeviceLooksLikeHIDPPVendorInterface(device)) {
        DDLogDebug("Haptics: Ignoring non-HID++ Logitech interface %@", MFDeviceDebugName(device));
        return;
    }

    for (MFHIDPPDevice *existing in _devices) {
        if (existing.device == device) {
            DDLogDebug("Haptics: HID++ interface was already registered %@", existing.identifier);
            return;
        }
    }

    uint32_t productID = MFFourCCFromProperty(device, CFSTR(kIOHIDProductIDKey));
    NSString *identifier = [NSString stringWithFormat:@"%p", device];

    NSArray<NSNumber *> *probeSlots;
    if (productID == kMFMXMaster4ProductID) {
        probeSlots = @[@0xFF];
    } else {
        /// Bolt/Unifying receivers multiplex paired devices on slots 1...6. The MX Master 4 can
        /// also use 0xFF on a direct connection, so probe that too for unknown direct transports.
        probeSlots = @[@1, @2, @3, @4, @5, @6, @0xFF];
    }

    MFHIDPPDevice *wrapper = [[MFHIDPPDevice alloc] initWithIOHIDDevice:device identifier:identifier probeSlots:probeSlots];
    if (wrapper.inputReportBuffer == NULL) {
        DDLogError("Haptics: Could not allocate input report buffer");
        return;
    }

    IOReturn openResult = IOHIDDeviceOpen(device, kIOHIDOptionsTypeNone);
    if (openResult != kIOReturnSuccess) {
        DDLogError("Haptics: IOHIDDeviceOpen failed for %@: 0x%08x (%s)", MFDeviceDebugName(device), openResult, mach_error_string(openResult));
        return;
    }
    wrapper.opened = YES;

    IOHIDDeviceRegisterInputReportCallback(device, wrapper.inputReportBuffer, 64, &MFHapticsInputReportCallback, (__bridge void *)wrapper);
    IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), kCFRunLoopCommonModes);
    [_devices addObject:wrapper];
    [_probeQueue addObject:wrapper];

    DDLogInfo("Haptics: Found Logitech HID++ interface %@ (PID 0x%04x)", MFDeviceDebugName(device), productID);
    [self processPendingWork];
}

- (void)handleDeviceRemoval:(IOHIDDeviceRef)device {
    MFHIDPPDevice *removed = nil;
    for (MFHIDPPDevice *wrapper in _devices) {
        if (wrapper.device == device) {
            removed = wrapper;
            break;
        }
    }
    if (removed == nil) return;

    DDLogInfo("Haptics: HID++ interface removed %@", removed.identifier);

    IOHIDDeviceRegisterInputReportCallback(removed.device, removed.inputReportBuffer, 64, NULL, NULL);
    IOHIDDeviceUnscheduleFromRunLoop(removed.device, CFRunLoopGetCurrent(), kCFRunLoopCommonModes);
    if (removed.opened) {
        IOReturn closeResult = IOHIDDeviceClose(removed.device, kIOHIDOptionsTypeNone);
        if (closeResult != kIOReturnSuccess) {
            DDLogDebug("Haptics: IOHIDDeviceClose returned 0x%08x for %@", closeResult, removed.identifier);
        }
        removed.opened = NO;
    }
    [_probeQueue removeObject:removed];
    [_devices removeObject:removed];

    /// Drop the request silently: its completion blocks capture the removed device and must not
    /// continue the handshake or schedule further requests.
    if (_pendingRequest != nil && _pendingRequest.device == removed) {
        [_pendingRequest.timeoutTimer invalidate];
        _pendingRequest.timeoutTimer = nil;
        _pendingRequest.completion = nil;
        _pendingRequest = nil;
    }

    if (_activeDevice == removed) {
        _activeDevice = nil;
        [self clearPendingTrigger];
        DDLogInfo("Haptics: Active haptic device disconnected");

        for (MFHIDPPDevice *candidate in _devices) {
            if (candidate.ready) {
                _activeDevice = candidate;
                candidate.needsConfigSync = YES;
                break;
            }
        }
    }
    [self updateSupportedDeviceStateAfterRemoval];
    [self processPendingWork];
}

#pragma mark - Work scheduling

- (void)processPendingWork {
    if (_pendingRequest != nil) return;

    /// Prefer work for an already-ready device over probing other Logitech interfaces so a second
    /// unrelated Logitech device can never delay a haptic gesture.
    MFHIDPPDevice *active = _activeDevice;
    if (active != nil && active.ready) {
        BOOL enabled = NO;
        uint8_t intensity = 0;
        uint8_t waveform = 0;
        NSUInteger generation = 0;
        BOOL hasUnconsumedSettings = [self snapshotUnconsumedSettingsEnabled:&enabled intensity:&intensity waveform:&waveform generation:&generation consume:NO];
        if (hasUnconsumedSettings || active.needsConfigSync) {
            [self applySettingsEnabled:enabled intensity:intensity generation:generation];
            return;
        }

        uint8_t triggerWaveform = 0;
        if ([self takePendingTriggerWaveformID:&triggerWaveform]) {
            [self playWaveform:triggerWaveform];
            return;
        }
    }

    if (_probeQueue.count > 0) {
        MFHIDPPDevice *device = _probeQueue.firstObject;
        [self probeNextSlotForDevice:device];
    }
}

#pragma mark - Device probing and handshake

- (void)probeNextSlotForDevice:(MFHIDPPDevice *)device {
    if (device.nextProbeSlotIndex >= device.probeSlots.count) {
        DDLogInfo("Haptics: Device %@ does not expose Haptic Feedback feature 0x19B0", device.identifier);
        [_probeQueue removeObject:device];
        [self processPendingWork];
        return;
    }

    uint8_t slot = device.probeSlots[device.nextProbeSlotIndex].unsignedCharValue;
    device.nextProbeSlotIndex += 1;
    device.deviceIndex = slot;
    device.featureIndex = 0;
    device.ready = NO;

    MFHIDPPFrame *request = [MFHIDPPProtocol requestWithDeviceIndex:slot
                                                      featureIndex:kMFHIDPPRootFeatureIndex
                                                          function:0x00
                                                           payload:[MFHIDPPProtocol rootFeatureLookupPayloadWithFeatureID:kMFHIDPPHapticsFeatureID]
                                                        softwareID:kMFHIDPPDefaultSoftwareID];

    __weak typeof(self) weakSelf = self;
    [self sendRequest:request forDevice:device retries:kMFHapticsRequestRetries completion:^(MFHIDPPFrame *response, MFHIDPPErrorCode errorCode, BOOL timedOut) {
        HapticsController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        if (timedOut) {
            DDLogDebug("Haptics: Root lookup timed out on %@ slot 0x%02x", device.identifier, slot);
            [strongSelf probeNextSlotForDevice:device];
            return;
        }
        if (response == nil || errorCode != MFHIDPPErrorCodeNone) {
            [strongSelf probeNextSlotForDevice:device];
            return;
        }

        const uint8_t *payload = response.payload.bytes;
        uint8_t featureIndex = payload[0];
        if (featureIndex == 0 || featureIndex == kMFHIDPPErrorFeatureIndex) {
            [strongSelf probeNextSlotForDevice:device];
            return;
        }

        device.featureIndex = featureIndex;
        DDLogInfo("Haptics: Found Haptic Feedback on %@ at device index 0x%02x, feature index 0x%02x", device.identifier, slot, featureIndex);
        [strongSelf fetchCapabilitiesForDevice:device];
    }];
}

- (void)fetchCapabilitiesForDevice:(MFHIDPPDevice *)device {
    MFHIDPPFrame *request = [MFHIDPPProtocol requestWithDeviceIndex:device.deviceIndex
                                                      featureIndex:device.featureIndex
                                                          function:kMFHIDPPHapticsFunctionGetCapabilities
                                                           payload:nil
                                                        softwareID:kMFHIDPPDefaultSoftwareID];
    __weak typeof(self) weakSelf = self;
    [self sendRequest:request forDevice:device retries:kMFHapticsRequestRetries completion:^(MFHIDPPFrame *response, MFHIDPPErrorCode errorCode, BOOL timedOut) {
        HapticsController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        MFHapticsCapabilities *capabilities = response != nil && errorCode == MFHIDPPErrorCodeNone
            ? [MFHapticsCapabilities capabilitiesWithPayload:response.payload]
            : nil;
        if (capabilities == nil) {
            DDLogError("Haptics: getCapabilities failed on %@ (error 0x%02x, timeout: %d)", device.identifier, errorCode, timedOut);
            [strongSelf abandonProbeForDevice:device];
            return;
        }
        device.capabilities = capabilities;
        DDLogInfo("Haptics: Waveform capability mask 0x%08x on %@", capabilities.waveformMask, device.identifier);
        [strongSelf fetchConfigForDevice:device];
    }];
}

- (void)fetchConfigForDevice:(MFHIDPPDevice *)device {
    MFHIDPPFrame *request = [MFHIDPPProtocol requestWithDeviceIndex:device.deviceIndex
                                                      featureIndex:device.featureIndex
                                                          function:kMFHIDPPHapticsFunctionGetConfig
                                                           payload:nil
                                                        softwareID:kMFHIDPPDefaultSoftwareID];
    __weak typeof(self) weakSelf = self;
    [self sendRequest:request forDevice:device retries:kMFHapticsRequestRetries completion:^(MFHIDPPFrame *response, MFHIDPPErrorCode errorCode, BOOL timedOut) {
        HapticsController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        MFHapticsDeviceConfig *config = response != nil && errorCode == MFHIDPPErrorCodeNone
            ? [MFHapticsDeviceConfig configWithPayload:response.payload]
            : nil;
        if (config == nil) {
            DDLogError("Haptics: getConfig failed on %@ (error 0x%02x, timeout: %d)", device.identifier, errorCode, timedOut);
            [strongSelf abandonProbeForDevice:device];
            return;
        }
        device.deviceConfig = config;
        [strongSelf fetchStatusForDevice:device];
    }];
}

- (void)fetchStatusForDevice:(MFHIDPPDevice *)device {
    MFHIDPPFrame *request = [MFHIDPPProtocol requestWithDeviceIndex:device.deviceIndex
                                                      featureIndex:device.featureIndex
                                                          function:kMFHIDPPHapticsFunctionGetStatus
                                                           payload:nil
                                                        softwareID:kMFHIDPPDefaultSoftwareID];
    __weak typeof(self) weakSelf = self;
    [self sendRequest:request forDevice:device retries:kMFHapticsRequestRetries completion:^(MFHIDPPFrame *response, MFHIDPPErrorCode errorCode, BOOL timedOut) {
        HapticsController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        MFHapticsStatus *status = response != nil && errorCode == MFHIDPPErrorCodeNone
            ? [MFHapticsStatus statusWithPayload:response.payload]
            : nil;
        if (status == nil) {
            DDLogInfo("Haptics: getStatus unavailable on %@ (error 0x%02x, timeout: %d); continuing", device.identifier, errorCode, timedOut);
        } else if (!status.playbackAllowed) {
            DDLogInfo("Haptics: Device %@ reports playback not currently allowed (status 0x%02x)", device.identifier, status.rawStatus);
        }
        [strongSelf finishHandshakeForDevice:device];
    }];
}

- (void)finishHandshakeForDevice:(MFHIDPPDevice *)device {
    if (device.deviceConfig == nil) {
        [self abandonProbeForDevice:device];
        return;
    }

    device.ready = YES;
    device.needsConfigSync = YES;
    [_probeQueue removeObject:device];

    /// Keep an already-working device active. This also avoids overwriting `_activeDevice` if a
    /// second wrapper (e.g. a receiver with multiple HID++ interfaces) finishes its handshake.
    if (_activeDevice == nil || !_activeDevice.ready) {
        _activeDevice = device;
    }

    DDLogInfo("Haptics: Device %@ ready", device.identifier);

    /// A device is only considered haptics-capable if it also advertises at least one waveform.
    if (device.capabilities.waveformMask != 0) {
        [self setSupportedDeviceConnected:YES];
    }

    [self processPendingWork];
}

- (void)abandonProbeForDevice:(MFHIDPPDevice *)device {
    device.ready = NO;
    [_probeQueue removeObject:device];
    if (_activeDevice == device) _activeDevice = nil;
    [self processPendingWork];
}

#pragma mark - Applying config and playing waveform

- (void)applySettingsEnabled:(BOOL)enabled intensity:(uint8_t)intensity generation:(NSUInteger)generation {
    MFHIDPPDevice *device = _activeDevice;
    if (device == nil) return;

    /// Do not claim the device's firmware config just because MMF starts up with haptics disabled.
    ///     Once we have written config to it during this connection, we also write the disabled
    ///     flag when the user turns haptics off.
    if (!enabled && !device.wroteConfig) {
        device.needsConfigSync = NO;
        [self markSettingsConsumedThroughGeneration:generation];
        [self processPendingWork];
        return;
    }

    /// Re-read flags so unknown/power-save bits set by Options+ or firmware are preserved.
    MFHIDPPFrame *getRequest = [MFHIDPPProtocol requestWithDeviceIndex:device.deviceIndex
                                                         featureIndex:device.featureIndex
                                                             function:kMFHIDPPHapticsFunctionGetConfig
                                                              payload:nil
                                                           softwareID:kMFHIDPPDefaultSoftwareID];
    __weak typeof(self) weakSelf = self;
    [self sendRequest:getRequest forDevice:device retries:kMFHapticsRequestRetries completion:^(MFHIDPPFrame *response, MFHIDPPErrorCode errorCode, BOOL timedOut) {
        HapticsController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        MFHapticsDeviceConfig *current = response != nil && errorCode == MFHIDPPErrorCodeNone
            ? [MFHapticsDeviceConfig configWithPayload:response.payload]
            : device.deviceConfig;
        if (current == nil) {
            device.needsConfigSync = NO;
            [strongSelf markSettingsConsumedThroughGeneration:generation];
            [strongSelf processPendingWork];
            return;
        }
        device.deviceConfig = current;

        uint8_t desiredFlags = [current flagsBySettingEnabled:enabled];
        if (desiredFlags == current.flags && current.intensity == intensity) {
            device.needsConfigSync = NO;
            [strongSelf markSettingsConsumedThroughGeneration:generation];
            [strongSelf processPendingWork];
            return;
        }

        NSData *payload = [current payloadBySettingEnabled:enabled intensity:intensity];
        if (payload == nil) {
            device.needsConfigSync = NO;
            [strongSelf markSettingsConsumedThroughGeneration:generation];
            [strongSelf processPendingWork];
            return;
        }
        MFHIDPPFrame *setRequest = [MFHIDPPProtocol requestWithDeviceIndex:device.deviceIndex
                                                             featureIndex:device.featureIndex
                                                                 function:kMFHIDPPHapticsFunctionSetConfig
                                                                  payload:payload
                                                               softwareID:kMFHIDPPDefaultSoftwareID];
        [strongSelf sendRequest:setRequest forDevice:device retries:kMFHapticsRequestRetries completion:^(MFHIDPPFrame *setResponse, MFHIDPPErrorCode setErrorCode, BOOL setTimedOut) {
            if (setResponse != nil && setErrorCode == MFHIDPPErrorCodeNone) {
                MFHapticsDeviceConfig *applied = [MFHapticsDeviceConfig configWithPayload:setResponse.payload];
                if (applied != nil) device.deviceConfig = applied;
                device.wroteConfig = YES;
            } else {
                DDLogError("Haptics: Dynamic setConfig failed on %@ (error 0x%02x, timeout: %d)", device.identifier, setErrorCode, setTimedOut);
            }
            device.needsConfigSync = NO;
            [strongSelf markSettingsConsumedThroughGeneration:generation];
            [strongSelf processPendingWork];
        }];
    }];
}

- (void)playWaveform:(uint8_t)desiredWaveform {
    MFHIDPPDevice *device = _activeDevice;
    if (device == nil || !device.ready) return;

    /// Re-check the latest settings so a trigger queued just before the user disables haptics
    /// cannot still fire.
    BOOL enabled = NO;
    [self snapshotUnconsumedSettingsEnabled:&enabled intensity:NULL waveform:NULL generation:NULL consume:NO];
    if (!enabled) {
        [self clearPendingTrigger];
        [self processPendingWork];
        return;
    }

    uint32_t mask = device.capabilities.waveformMask;
    NSInteger chosen = [MFHIDPPProtocol preferredWaveformIDForCapabilityMask:mask desiredWaveformID:desiredWaveform];
    if (chosen < 0) {
        DDLogInfo("Haptics: Device %@ advertises no supported waveforms; skipping playback", device.identifier);
        [self processPendingWork];
        return;
    }
    if (chosen != desiredWaveform) {
        DDLogDebug("Haptics: Configured waveform 0x%02x unsupported by mask 0x%08x; using 0x%02lx", desiredWaveform, mask, (long)chosen);
    }

    MFHIDPPFrame *request = [MFHIDPPProtocol requestWithDeviceIndex:device.deviceIndex
                                                      featureIndex:device.featureIndex
                                                          function:kMFHIDPPHapticsFunctionPlayWaveform
                                                           payload:[MFHIDPPProtocol hapticsPlayPayloadWithWaveformID:(uint8_t)chosen]
                                                        softwareID:kMFHIDPPDefaultSoftwareID];
    __weak typeof(self) weakSelf = self;
    [self sendRequest:request forDevice:device retries:0 completion:^(MFHIDPPFrame *response, MFHIDPPErrorCode errorCode, BOOL timedOut) {
        HapticsController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        if (response == nil || errorCode != MFHIDPPErrorCodeNone) {
            DDLogInfo("Haptics: playWaveform 0x%02lx failed on %@ (error 0x%02x, timeout: %d)", (long)chosen, device.identifier, errorCode, timedOut);
        }
        [strongSelf processPendingWork];
    }];
}

#pragma mark - Request transport

- (void)sendRequest:(MFHIDPPFrame *)request
          forDevice:(MFHIDPPDevice *)device
            retries:(NSUInteger)retries
         completion:(void (^)(MFHIDPPFrame * _Nullable response, MFHIDPPErrorCode errorCode, BOOL timedOut))completion {
    if (_pendingRequest != nil) {
        DDLogError("Haptics: Internal error: overlapping HID++ requests");
        completion(nil, MFHIDPPErrorCodeBusy, NO);
        return;
    }

    MFHIDPPPendingRequest *pending = [[MFHIDPPPendingRequest alloc] init];
    pending.device = device;
    pending.request = request;
    pending.retriesRemaining = retries;
    pending.completion = completion;
    _pendingRequest = pending;
    [self transmitPendingRequest:pending];
}

- (void)transmitPendingRequest:(MFHIDPPPendingRequest *)pending {
    NSData *wireData = [pending.request wireData];
    if (wireData.length < 2) {
        [self finishPendingRequest:pending response:nil errorCode:MFHIDPPErrorCodeInvalidArgument timedOut:NO];
        return;
    }
    /// For numbered reports `IOHIDDeviceSetReport` expects the report ID as both the separate
    /// `reportID` argument and the first byte of the report buffer (matching HIDAPI's macOS
    /// backend and the verified `mx-haptics` implementation).
    IOReturn result = IOHIDDeviceSetReport(pending.device.device,
                                           kIOHIDReportTypeOutput,
                                           pending.request.reportID,
                                           wireData.bytes,
                                           (CFIndex)wireData.length);
    if (result != kIOReturnSuccess) {
        DDLogError("Haptics: IOHIDDeviceSetReport failed for %@: 0x%08x (%s)", pending.device.identifier, result, mach_error_string(result));
        [self finishPendingRequest:pending response:nil errorCode:MFHIDPPErrorCodeHardwareError timedOut:NO];
        return;
    }

    [pending.timeoutTimer invalidate];
    __weak typeof(self) weakSelf = self;
    __weak MFHIDPPPendingRequest *weakPending = pending;
    NSTimer *timer = [NSTimer timerWithTimeInterval:kMFHapticsRequestTimeout repeats:NO block:^(NSTimer * _Nonnull t) {
        HapticsController *strongSelf = weakSelf;
        MFHIDPPPendingRequest *strongPending = weakPending;
        if (strongSelf == nil || strongPending == nil) return;
        if (strongSelf->_pendingRequest != strongPending) return;
        if (strongPending.retriesRemaining > 0) {
            strongPending.retriesRemaining -= 1;
            DDLogDebug("Haptics: HID++ request timed out; retrying");
            [strongSelf transmitPendingRequest:strongPending];
        } else {
            [strongSelf finishPendingRequest:strongPending response:nil errorCode:MFHIDPPErrorCodeNone timedOut:YES];
        }
    }];
    pending.timeoutTimer = timer;
    [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSDefaultRunLoopMode];
}

- (void)finishPendingRequest:(MFHIDPPPendingRequest *)pending
                    response:(nullable MFHIDPPFrame *)response
                   errorCode:(MFHIDPPErrorCode)errorCode
                    timedOut:(BOOL)timedOut {
    if (_pendingRequest != pending) return;
    [pending.timeoutTimer invalidate];
    pending.timeoutTimer = nil;
    _pendingRequest = nil;

    void (^completion)(MFHIDPPFrame * _Nullable, MFHIDPPErrorCode, BOOL) = pending.completion;
    pending.completion = nil;
    if (completion != nil) completion(response, errorCode, timedOut);
    [self processPendingWork];
}

- (void)handleInputReportData:(NSData *)data {
    if (_pendingRequest == nil) return;

    MFHIDPPFrame *frame = [MFHIDPPFrame frameWithWireData:data];
    if (frame == nil) return;

    MFHIDPPPendingRequest *pending = _pendingRequest;
    if (frame.deviceIndex != pending.request.deviceIndex) return;

    if ([frame isErrorReplyForRequest:pending.request]) {
        MFHIDPPErrorCode code = [frame errorCodeForRequest:pending.request];
        DDLogDebug("Haptics: HID++ error reply 0x%02x for feature index 0x%02x function 0x%02x", code, pending.request.featureIndex, pending.request.function);
        [self finishPendingRequest:pending response:frame errorCode:code timedOut:NO];
        return;
    }
    if ([frame matchesRequest:pending.request]) {
        [self finishPendingRequest:pending response:frame errorCode:MFHIDPPErrorCodeNone timedOut:NO];
    }
}

#pragma mark - C callbacks

static void MFHapticsDeviceMatchingCallback(void *context, IOReturn result, void *sender, IOHIDDeviceRef device) {
    HapticsController *controller = (__bridge HapticsController *)context;
    if (controller == nil) return;
    [controller handleDeviceMatching:device];
}

static void MFHapticsDeviceRemovalCallback(void *context, IOReturn result, void *sender, IOHIDDeviceRef device) {
    HapticsController *controller = (__bridge HapticsController *)context;
    if (controller == nil) return;
    [controller handleDeviceRemoval:device];
}

static void MFHapticsInputReportCallback(void *context, IOReturn result, void *sender, IOHIDReportType reportType, uint32_t reportID, uint8_t *report, CFIndex reportLength) {
    MFHIDPPDevice *wrapper = (__bridge MFHIDPPDevice *)context;
    if (wrapper == nil) return;
    HapticsController *controller = _shared;
    if (controller == nil) return;

    /// On macOS the callback buffer may or may not prefix the report ID depending on the device.
    /// Normalise into HID++ wire format `[reportID, ...payload]`.
    uint8_t wire[64];
    CFIndex wireLength = 0;
    if (reportLength > 0 && (report[0] == kMFHIDPPReportIDShort || report[0] == kMFHIDPPReportIDLong)) {
        wireLength = MIN((CFIndex)sizeof(wire), reportLength);
        memcpy(wire, report, (size_t)wireLength);
    } else {
        if (reportID != kMFHIDPPReportIDShort && reportID != kMFHIDPPReportIDLong) return;
        if (reportLength + 1 > (CFIndex)sizeof(wire)) return;
        wire[0] = (uint8_t)reportID;
        memcpy(wire + 1, report, (size_t)reportLength);
        wireLength = reportLength + 1;
    }

    NSData *data = [NSData dataWithBytes:wire length:(NSUInteger)wireLength];
    [controller handleInputReportData:data];
}

@end
