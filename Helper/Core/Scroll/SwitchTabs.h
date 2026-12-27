// SwitchTabs.h
// Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)

#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>

/// The event tap already excludes continuous, phased and diagonal input.
/// Only consume a discrete vertical tick, regardless of its accelerated magnitude.
static inline BOOL switchTabsForWheelEvent(CGEventRef event, void (^perform)(CGKeyCode, CGEventFlags)) {
    int64_t delta = CGEventGetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis1);
    if (delta == 0 || CGEventGetIntegerValueField(event, kCGScrollWheelEventMomentumPhase) != 0) return NO;

    /// Undo macOS natural scrolling, independent of MMF's Reverse Direction.
    BOOL wheelUp = (delta > 0) != [NSEvent eventWithCGEvent:event].isDirectionInvertedFromDevice;
    perform(kVK_Tab, kCGEventFlagMaskControl | (wheelUp ? kCGEventFlagMaskShift : 0));
    return YES;
}
