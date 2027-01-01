//
// --------------------------------------------------------------------------
// HiddenSideButtons.h
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CGEvent.h>
#import <IOKit/hid/IOHIDDevice.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    uint8_t reportID;        /// 0 if the mouse doesn't number its reports
    CFIndex reportLength;    /// In bytes, including the leading report ID byte if there is one
    CFIndex firstButtonBit;  /// Absolute bit position of Button 1. Button n is at firstButtonBit + n - 1
} MFHiddenSideButtonsLayout;

/// YES only for mice that reserve, but don't declare, Buttons 4 and 5. NO for keyboards and damaged descriptors.
BOOL MFHiddenSideButtonsFindLayout(NSData *_Nullable reportDescriptor, MFHiddenSideButtonsLayout *outLayout);

typedef NS_ENUM(int, MFHiddenSideButtonsReadResult) {
    kMFHiddenSideButtonsReadState,
    kMFHiddenSideButtonsReadOtherReport,
    kMFHiddenSideButtonsReadMalformed
};

/// outPressed: bit 0 = Button 4, bit 1 = Button 5. Only written for kMFHiddenSideButtonsReadState.
MFHiddenSideButtonsReadResult MFHiddenSideButtonsReadReport(MFHiddenSideButtonsLayout layout, uint32_t reportID,
                                                            const uint8_t *report, CFIndex length, uint8_t *outPressed);

@interface HiddenSideButtons : NSObject

/// nil unless device is a known affected Bluetooth mouse with the expected descriptor defect.
/// opened: whether IOHIDDeviceOpen succeeded. If not, it's tried again while listening.
+ (instancetype _Nullable)hiddenSideButtonsForDevice:(IOHIDDeviceRef)device opened:(BOOL)opened;

@property (nonatomic, copy, nullable) BOOL (^userIsActive)(void);

/// During stop, handle each release synchronously. Return YES to forward it past the Helper's HID tap.
@property (nonatomic, copy, nullable) BOOL (^handleReleaseOnStop)(NSNumber *button, CGEventRef event);

/// Start and stop on the run loop that schedules the HID manager.
- (void)startOnRunLoop:(CFRunLoopRef)runLoop;

/// Releases held buttons and stops listening. Idempotent.
- (void)stop;

@end

NS_ASSUME_NONNULL_END
