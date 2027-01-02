//
// --------------------------------------------------------------------------
// RazerSideButtons.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import "RazerSideButtons.h"
#import "Constants.h"
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/hid/IOHIDKeys.h>
#import <IOKit/hid/IOHIDUsageTables.h>
#import <IOKit/IOKitLib.h>

enum {
    kRazerReportIDKeyboard = 6,
    kRazerReportBytes = 4096,
    kRazerVirtualButtonFirst = 6,
    kRazerVirtualButtonCount = 1, /// Virtual Button 6 (third / Hypershift side button bound to F13)
};

static uint8_t virtualButtonMaskForKeyboardReport(uint32_t reportID, const uint8_t *report, CFIndex length) {
    if (!report || reportID != kRazerReportIDKeyboard || length < 2) return 0;

    /// The report buffer may or may not include the leading report ID byte.
    /// Layout after the report ID: modifier byte, then keyboard key slots (the mouse puts the key into
    /// the second slot, so scan every byte after the modifier byte for F13).
    CFIndex keyStart = (report[0] == reportID) ? 2 : 1;
    BOOL hasF13 = NO;
    for (CFIndex i = keyStart; i < length; i++) {
        if (report[i] == 0x68) { hasF13 = YES; break; } /// F13
    }
    return hasF13 ? 1 : 0;
}

static BOOL isKnownRazerV3XMouse(IOHIDDeviceRef device) {
    NSString *transport = (__bridge NSString *)IOHIDDeviceGetProperty(device, CFSTR(kIOHIDTransportKey));
    if (![transport isKindOfClass:NSString.class] || ![transport localizedCaseInsensitiveContainsString:@"bluetooth"]) return NO;

    NSNumber *vendorID = (__bridge NSNumber *)IOHIDDeviceGetProperty(device, CFSTR(kIOHIDVendorIDKey));
    NSNumber *productID = (__bridge NSNumber *)IOHIDDeviceGetProperty(device, CFSTR(kIOHIDProductIDKey));
    NSString *name = (__bridge NSString *)IOHIDDeviceGetProperty(device, CFSTR(kIOHIDProductKey));

    /// Razer Basilisk V3 X HyperSpeed over Bluetooth: 068E:00BA, advertised as "BSK V3 X HS".
    if ([vendorID isKindOfClass:NSNumber.class] && [productID isKindOfClass:NSNumber.class] &&
        vendorID.unsignedShortValue == 0x068E && productID.unsignedShortValue == 0x00BA) return YES;

    return [name isKindOfClass:NSString.class] &&
           ([name localizedCaseInsensitiveContainsString:@"bsk v3 x"] ||
            [name localizedCaseInsensitiveContainsString:@"basilisk v3 x"]);
}

@implementation RazerSideButtons {
    IOHIDDeviceRef _device;
    CFRunLoopRef _runLoop;
    BOOL _opened;
    CFRunLoopTimerRef _openTimer;
    uint8_t _report[kRazerReportBytes];

    CGEventSourceRef _source;
    CGPoint _lastLocation;
    uint64_t _senderID;
    BOOL _waitingForNeutral;
    uint8_t _pressed;
}

+ (instancetype)sideButtonsForDevice:(IOHIDDeviceRef)device opened:(BOOL)opened {
    if (!isKnownRazerV3XMouse(device)) return nil;

    RazerSideButtons *reader = [[self alloc] init];
    reader->_device = device;
    CFRetain(device);
    reader->_opened = opened;

    /// IOUtility tries the service itself before its parents when resolving the sender.
    io_service_t service = IOHIDDeviceGetService(device);
    uint64_t registryID;
    if (service && IORegistryEntryGetRegistryEntryID(service, &registryID) == KERN_SUCCESS) {
        reader->_senderID = registryID;
    }

    reader->_source = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    if (!reader->_source) return nil;
    CGEventSourceSetLocalEventsSuppressionInterval(reader->_source, 0);
    return reader;
}

- (void)startOnRunLoop:(CFRunLoopRef)runLoop {
    if (_runLoop) return;
    assert(runLoop == CFRunLoopGetCurrent());
    _runLoop = runLoop;
    CFRetain(runLoop);
    _waitingForNeutral = YES;
    if (_opened) {
        [self startReading];
        return;
    }

    /// Opening can fail while a mouse reconnects, for example after sleep. Retry while listening.
    __weak RazerSideButtons *weakSelf = self;
    _openTimer = CFRunLoopTimerCreateWithHandler(NULL, CFAbsoluteTimeGetCurrent() + 1, 2, 0, 0, ^(CFRunLoopTimerRef timer) {
        (void)timer;
        RazerSideButtons *reader = weakSelf;
        if (!reader || IOHIDDeviceOpen(reader->_device, kIOHIDOptionsTypeNone) != kIOReturnSuccess) return;
        reader->_opened = YES;
        [reader stopRetrying];
        [reader startReading];
    });
    CFRunLoopAddTimer(runLoop, _openTimer, kCFRunLoopCommonModes);
}

- (void)startReading {
    /// The owning Device keeps self and the report buffer alive until removal.
    /// Scheduling replaces the manager's schedule. Keep the same loop and mode until removal.
    IOHIDDeviceRegisterInputReportCallback(_device, _report, sizeof(_report), handleReport, (__bridge void *)self);
    IOHIDDeviceScheduleWithRunLoop(_device, _runLoop, kCFRunLoopCommonModes);
}

- (void)stopRetrying {
    if (!_openTimer) return;
    CFRunLoopTimerInvalidate(_openTimer);
    CFRelease(_openTimer);
    _openTimer = NULL;
}

- (void)stop {
    if (!_runLoop) return;
    assert(_runLoop == CFRunLoopGetCurrent());
    CFRunLoopRef runLoop = _runLoop;
    _runLoop = NULL;
    [self stopRetrying];
    if (_opened) {
        IOHIDDeviceUnscheduleFromRunLoop(_device, runLoop, kCFRunLoopCommonModes);
        /// IOKit identifies the callback to remove by its original context.
        IOHIDDeviceRegisterInputReportCallback(_device, _report, 0, NULL, (__bridge void *)self);
    }
    CFRelease(runLoop);
    [self updatePressed:0];
}

- (void)dealloc {
    [self stop];
    if (_source) CFRelease(_source);
    if (_device) CFRelease(_device);
}

#pragma mark - Input

static void handleReport(void *context, IOReturn result, void *sender, IOHIDReportType type,
                         uint32_t reportID, uint8_t *report, CFIndex length) {
    (void)sender;
    RazerSideButtons *reader = (__bridge RazerSideButtons *)context;
    if (!reader || !reader->_runLoop || type != kIOHIDReportTypeInput || reportID != kRazerReportIDKeyboard) return;

    if (result != kIOReturnSuccess) {
        reader->_waitingForNeutral = YES;
        [reader updatePressed:0];
        return;
    }

    uint8_t pressed = virtualButtonMaskForKeyboardReport(reportID, report, length);
    if (reader->_userIsActive && !reader->_userIsActive()) pressed = 0;
    if (reader->_waitingForNeutral) {
        if (pressed) return;
        reader->_waitingForNeutral = NO;
    }
    if (pressed != reader->_pressed) [reader updatePressed:pressed];
}

- (void)updatePressed:(uint8_t)pressed {
    for (int i = 0; i < kRazerVirtualButtonCount; i++) {
        uint8_t mask = (uint8_t)(1 << i);
        if (!((_pressed ^ pressed) & mask)) continue;

        BOOL down = (pressed & mask) != 0;
        CGEventRef snapshot = CGEventCreate(NULL);
        if (snapshot) {
            _lastLocation = CGEventGetLocation(snapshot);
            CFRelease(snapshot);
        } else if (down) {
            continue; /// A failed snapshot must still allow the final up.
        }

        uint64_t buttonNumber = kRazerVirtualButtonFirst + i;
        CGEventRef event = CGEventCreateMouseEvent(_source, down ? kCGEventOtherMouseDown : kCGEventOtherMouseUp,
                                                   _lastLocation, kCGMouseButtonCenter);
        if (!event) continue;
        CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, (int64_t)(buttonNumber - 1)); /// Quartz is zero-based.
        CGEventSetIntegerValueField(event, kCGMouseEventClickState, 1);
        CGEventSetDoubleValueField(event, kCGMouseEventPressure, down ? 1 : 0); /// ButtonInputReceiver tests pressure.
        CGEventSetFlags(event, CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState));
        /// A release during removal can outlive the registry entry.
        if (_runLoop && _senderID) {
            CGEventSetIntegerValueField(event, (CGEventField)kMFCGEventFieldSenderID, (int64_t)_senderID);
        }

        _pressed ^= mask;
        if (!_runLoop && _handleReleaseOnStop) {
            if (_handleReleaseOnStop(@(buttonNumber), event)) CGEventPost(kCGSessionEventTap, event);
        } else {
            CGEventPost(kCGHIDEventTap, event);
        }
        CFRelease(event);
    }
}

@end
