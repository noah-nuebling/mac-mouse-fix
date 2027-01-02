//
// --------------------------------------------------------------------------
// HiddenSideButtons.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import "HiddenSideButtons.h"
#import "Constants.h"
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/hid/IOHIDKeys.h>
#import <IOKit/hid/IOHIDUsageTables.h>

#pragma mark - Report descriptor

enum { maxReportBytes = 4096 };

typedef struct {
    uint32_t usagePage, reportSize, reportCount;
    uint8_t reportID;
} HIDGlobals;

typedef struct {
    uint32_t page, lowest, highest, rangeMinimum;
    BOOL pendingMinimum;
} HIDUsages;

BOOL MFHiddenSideButtonsFindLayout(NSData *reportDescriptor, MFHiddenSideButtonsLayout *outLayout) {

    /// Track only the global items that affect input offsets and the usages for the next main item.
    HIDGlobals globals = {0}, stack[16];
    NSUInteger stackDepth = 0, depth = 0, applicationDepth = 0;
    BOOL mouse = NO, numbered = NO;
    HIDUsages usages = {0};
    uint32_t inputBits[256] = {0};
    MFHiddenSideButtonsLayout layout = {0};
    BOOL found = NO;

    const uint8_t *bytes = reportDescriptor.bytes;
    NSUInteger length = reportDescriptor.length;
    for (NSUInteger i = 0; i < length; ) {
        uint8_t prefix = bytes[i++];
        if (prefix == 0xFE) { /// Long item: payload length, tag, payload
            if (length - i < 2 || length - i - 2 < bytes[i]) return NO;
            i += 2 + bytes[i];
            continue;
        }

        unsigned size = prefix & 3;
        if (size == 3) size = 4;
        if (length - i < size) return NO;
        uint32_t value = 0;
        for (unsigned j = 0; j < size; j++) value |= (uint32_t)bytes[i++] << (8 * j);

        uint8_t tag = prefix & 0xFC;
        BOOL mainItem = (prefix & 0x0C) == 0;
        if (mainItem && usages.pendingMinimum) return NO;
        switch (tag) {
            case 0x04: /// Usage Page
                if (!value || value > UINT16_MAX || value == kHIDPage_KeyboardOrKeypad) return NO;
                globals.usagePage = value;
                break;
            case 0x74: globals.reportSize = value; break;
            case 0x94: globals.reportCount = value; break;
            case 0x84: /// Report ID
                if (!value || value > UINT8_MAX || inputBits[0]) return NO;
                numbered = YES;
                globals.reportID = (uint8_t)value;
                break;
            case 0xA4: /// Push
                if (size || stackDepth == sizeof(stack) / sizeof(*stack)) return NO;
                stack[stackDepth++] = globals;
                break;
            case 0xB4: /// Pop
                if (size || !stackDepth) return NO;
                globals = stack[--stackDepth];
                break;

            case 0x08: /// Usage
            case 0x18: /// Usage Minimum
            case 0x28: { /// Usage Maximum
                /// Extended usages carry their own page. Don't interpret mixed pages as one button range.
                uint32_t page = size == 4 ? value >> 16 : globals.usagePage;
                uint32_t usage = value & 0xFFFF;
                if (!size || !page || page == kHIDPage_KeyboardOrKeypad || (usages.page && page != usages.page)) return NO;
                if (usages.pendingMinimum != (tag == 0x28)) return NO;
                if (usages.pendingMinimum && usage < usages.rangeMinimum) return NO;
                usages.pendingMinimum = tag == 0x18;
                if (usages.pendingMinimum) usages.rangeMinimum = usage;
                if (!usages.page || usage < usages.lowest) usages.lowest = usage;
                if (usage > usages.highest) usages.highest = usage;
                usages.page = page;
                break;
            }

            case 0xA0: /// Collection
                if (!size) return NO;
                if (usages.page == kHIDPage_GenericDesktop && usages.lowest <= kHIDUsage_GD_Keypad &&
                    usages.highest >= kHIDUsage_GD_Keyboard) return NO;
                depth++;
                if (!applicationDepth && value == kIOHIDElementCollectionTypeApplication) {
                    applicationDepth = depth;
                    mouse = usages.page == kHIDPage_GenericDesktop &&
                            (usages.lowest == kHIDUsage_GD_Mouse || usages.lowest == kHIDUsage_GD_Pointer);
                }
                break;
            case 0xC0: /// End Collection
                if (size || !depth) return NO;
                if (depth == applicationDepth) {
                    applicationDepth = 0;
                    mouse = NO;
                }
                depth--;
                break;
            case 0x80: { /// Input
                if (!size || !depth || !globals.reportSize || !globals.reportCount) return NO;
                uint8_t reportID = globals.reportID;
                if (numbered && !reportID) return NO;
                uint32_t start = inputBits[reportID];
                if (!start && reportID) start = 8; /// The ID byte is part of the report.
                if (globals.reportCount > (maxReportBytes * 8 - start) / globals.reportSize) return NO;
                inputBits[reportID] = start + globals.reportCount * globals.reportSize;

                if (mouse && usages.page == kHIDPage_Button && !(value & 1)) { /// Data
                    /// Scan all reports so we never duplicate natively declared buttons.
                    if (usages.highest >= 4) return NO;
                    if (!found && usages.lowest == 1 && (value & 2) && globals.reportSize == 1) { /// Variable
                        /// All five bits must belong to this field and fit in one byte. Padding doesn't count.
                        if (globals.reportCount < 5 || start % 8 > 3) return NO;
                        layout.reportID = reportID;
                        layout.firstButtonBit = start;
                        found = YES;
                    }
                }
                break;
            }
            case 0x90: /// Output
            case 0xB0: /// Feature
                if (!size || !depth) return NO;
                break;
            default:
                if (mainItem || (prefix & 0x0C) == 0x0C) return NO; /// Unknown main item or reserved type
                break;
        }
        if (mainItem) usages = (HIDUsages){0}; /// Every main item consumes local state.
    }

    if (depth || stackDepth || usages.page || !found || inputBits[layout.reportID] % 8) return NO;
    layout.reportLength = inputBits[layout.reportID] / 8;
    *outLayout = layout;
    return YES;
}

MFHiddenSideButtonsReadResult MFHiddenSideButtonsReadReport(MFHiddenSideButtonsLayout layout, uint32_t reportID,
                                                            const uint8_t *report, CFIndex length, uint8_t *outPressed) {
    if (reportID != layout.reportID) return kMFHiddenSideButtonsReadOtherReport;

    CFIndex byte = layout.firstButtonBit / 8;
    CFIndex shift = layout.firstButtonBit % 8;
    if (!report || layout.reportLength > maxReportBytes || layout.firstButtonBit < 0 || shift > 3 ||
        byte >= layout.reportLength || (reportID && byte == 0)) return kMFHiddenSideButtonsReadMalformed;

    /// Some callbacks omit the leading report ID.
    if (reportID && length == layout.reportLength - 1) {
        byte--;
    } else if (length != layout.reportLength || (reportID && report[0] != reportID)) {
        return kMFHiddenSideButtonsReadMalformed;
    }

    *outPressed = (report[byte] >> (shift + 3)) & 3;
    return kMFHiddenSideButtonsReadState;
}

#pragma mark - Devices

static BOOL isKnownMouse(IOHIDDeviceRef device) {
    id vendorID = (__bridge id)IOHIDDeviceGetProperty(device, CFSTR(kIOHIDVendorIDKey));
    id productID = (__bridge id)IOHIDDeviceGetProperty(device, CFSTR(kIOHIDProductIDKey));
    NSString *name = (__bridge NSString *)IOHIDDeviceGetProperty(device, CFSTR(kIOHIDProductKey));

    /// Lofree Touch (OE909)
    return ([vendorID isEqual:@9354] && [productID isEqual:@33382]) ||
           ([name isKindOfClass:NSString.class] && ([name localizedCaseInsensitiveContainsString:@"lofree"] ||
                                                    [name localizedCaseInsensitiveContainsString:@"oe909"]));
}

@implementation HiddenSideButtons {
    IOHIDDeviceRef _device;
    MFHiddenSideButtonsLayout _layout;
    CFRunLoopRef _runLoop;
    BOOL _opened;
    CFRunLoopTimerRef _openTimer;
    uint8_t _report[maxReportBytes];

    CGEventSourceRef _source;
    CGPoint _lastLocation;
    uint64_t _senderID;
    BOOL _waitingForNeutral;
    uint8_t _pressed;
}

+ (instancetype)hiddenSideButtonsForDevice:(IOHIDDeviceRef)device opened:(BOOL)opened {

    NSString *transport = (__bridge NSString *)IOHIDDeviceGetProperty(device, CFSTR(kIOHIDTransportKey));
    if (![transport isKindOfClass:NSString.class] || ![transport localizedCaseInsensitiveContainsString:@"bluetooth"] ||
        !isKnownMouse(device)) return nil;

    NSData *descriptor = (__bridge NSData *)IOHIDDeviceGetProperty(device, CFSTR(kIOHIDReportDescriptorKey));
    MFHiddenSideButtonsLayout layout;
    if (![descriptor isKindOfClass:NSData.class] || !MFHiddenSideButtonsFindLayout(descriptor, &layout)) return nil;

    HiddenSideButtons *reader = [[self alloc] init];
    reader->_layout = layout;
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

    /// Opening can fail while a mouse reconnects, for example after sleep. Without a retry, its side buttons would stay dead.
    __weak HiddenSideButtons *weakSelf = self;
    _openTimer = CFRunLoopTimerCreateWithHandler(NULL, CFAbsoluteTimeGetCurrent() + 1, 2, 0, 0, ^(CFRunLoopTimerRef timer) {
        (void)timer;
        HiddenSideButtons *reader = weakSelf;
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
    HiddenSideButtons *reader = (__bridge HiddenSideButtons *)context;
    if (!reader || !reader->_runLoop || type != kIOHIDReportTypeInput || reportID != reader->_layout.reportID) return;

    uint8_t pressed;
    if (result != kIOReturnSuccess ||
        MFHiddenSideButtonsReadReport(reader->_layout, reportID, report, length, &pressed) != kMFHiddenSideButtonsReadState) {
        reader->_waitingForNeutral = YES;
        [reader updatePressed:0];
        return;
    }

    if (reader->_userIsActive && !reader->_userIsActive()) pressed = 0;
    if (reader->_waitingForNeutral) {
        if (pressed) return;
        reader->_waitingForNeutral = NO;
    }
    if (pressed != reader->_pressed) [reader updatePressed:pressed];
}

- (void)updatePressed:(uint8_t)pressed {
    for (int i = 0; i < 2; i++) {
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

        CGEventRef event = CGEventCreateMouseEvent(_source, down ? kCGEventOtherMouseDown : kCGEventOtherMouseUp,
                                                   _lastLocation, kCGMouseButtonCenter);
        if (!event) continue;
        CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, 3 + i); /// Quartz is zero-based.
        CGEventSetIntegerValueField(event, kCGMouseEventClickState, 1);
        CGEventSetDoubleValueField(event, kCGMouseEventPressure, down ? 1 : 0); /// ButtonInputReceiver tests pressure.
        CGEventSetFlags(event, CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState));
        /// A release during removal can outlive the registry entry.
        if (_runLoop && _senderID) {
            CGEventSetIntegerValueField(event, (CGEventField)kMFCGEventFieldSenderID, (int64_t)_senderID);
        }

        _pressed ^= mask;
        if (!_runLoop && _handleReleaseOnStop) {
            if (_handleReleaseOnStop(@(4 + i), event)) CGEventPost(kCGSessionEventTap, event);
        } else {
            CGEventPost(kCGHIDEventTap, event);
        }
        CFRelease(event);
    }
}

@end
