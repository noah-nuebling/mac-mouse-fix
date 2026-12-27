// SwitchTabs.m
// Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)

// Run from the repository root with
// xcrun clang -Wall -Wextra -Werror Tests/SwitchTabs.m -framework Cocoa -o /tmp/test-switch-tabs && /tmp/test-switch-tabs

// Hardware regression checks in Chrome and iTerm2 with click and drag bound on the same button
// - Press mid-scroll. The first held notch switches tabs and stops ongoing scrolling.
// - Release mid-spin. The next notch scrolls normally and release sends no extra click.
// - Click, hold and drag separately. Each still performs its assigned action.
// - Repeat with natural scrolling and Reverse Direction toggled. Physical up always goes back.

#import "../Helper/Core/Scroll/SwitchTabs.h"
#include <assert.h>

static unsigned count;
static CGEventFlags lastFlags;

static void (^recordShortcut)(CGKeyCode, CGEventFlags) = ^(CGKeyCode key, CGEventFlags flags) {
    assert(key == kVK_Tab);
    lastFlags = flags;
    count++;
};

static void testSwitchTabs(void) {
    CGEventRef event = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, 1);
    assert(event);
    const CGEventFlags previous = kCGEventFlagMaskControl | kCGEventFlagMaskShift;
    const CGEventFlags next = kCGEventFlagMaskControl;

    // Identical timestamps, accelerated magnitudes, and immediate direction reversals.
    for (int inverted = 0; inverted <= 1; inverted++) {
        // Synthetic fixture for the read-only NSEvent direction flag.
        CGEventSetIntegerValueField(event, 137, inverted);
        assert([NSEvent eventWithCGEvent:event].isDirectionInvertedFromDevice == inverted);
        for (int i = 1; i <= 100; i++) {
            bool up = i % 5 != 0;
            int delta = (up != inverted) ? i : -i;
            CGEventSetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis1, delta);
            unsigned before = count;
            assert(switchTabsForWheelEvent(event, recordShortcut));
            assert(count == before + 1);
            assert(lastFlags == (up ? previous : next));
        }
    }

    // No consumption or modifier feedback for ignored events.
    CGEventSetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis1, 0);
    assert(!switchTabsForWheelEvent(event, recordShortcut));
    CGEventSetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis2, 10);
    assert(!switchTabsForWheelEvent(event, recordShortcut));
    CGEventSetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis2, 0);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis1, 10);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventMomentumPhase, 2);
    assert(!switchTabsForWheelEvent(event, recordShortcut));
    assert(count == 200);
    CFRelease(event);
}

int main(void) {
    @autoreleasepool {
        testSwitchTabs();
    }
}
