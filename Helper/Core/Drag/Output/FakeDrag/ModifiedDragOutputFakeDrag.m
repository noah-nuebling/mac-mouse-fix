//
// --------------------------------------------------------------------------
// ModifiedDragOutputFakeDrag.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2022
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import "ModifiedDragOutputFakeDrag.h"
#import "ModificationUtility.h"
#import "SharedUtility.h"
#import "HelperUtility.h"
#import "HapticsController.h"
#import "MFEventTap.h"

@implementation ModifiedDragOutputFakeDrag

/// Vars

static ModifiedDragState *_drag;
static MFMouseButtonNumber _fakeDragButtonNumber; /// Button number. Only used with modified drag of type kMFModifiedDragTypeFakeDrag.

/// Interface

+ (void)initializeWithDragState:(ModifiedDragState *)dragStateRef {
    
    _drag = dragStateRef;
    
    _fakeDragButtonNumber = ((NSNumber *)_drag->effectDict[kMFModifiedDragDictKeyFakeDragVariantButtonNumber]).intValue;
}

+ (void)handleBecameInUse {
    
    [ModificationUtility postMouseButton:_fakeDragButtonNumber down:YES];
}

+ (void)handleMouseInputWhileInUseWithDeltaX:(double)deltaX deltaY:(double)deltaY {
    
    CGPoint location;
    #if 0 /** [Sep 2026] Remove event param since we now use `coalescingDisplayLink` to optimize for high-polling-rate mice. If we activate this code again: Could just pass in location of last event? */
    if (event) {
        location = CGEventGetLocation(event); // I feel using `event` passed in from eventTap here makes things slighly more responsive that using `getPointerLocation()`
    } else
    #endif
    {
        location = getPointerLocation();
    }
    CGMouseButton button = CGMouseButton_From_MFMouseButtonNumber(_fakeDragButtonNumber);
    CGEventRef draggedEvent = CGEventCreateMouseEvent(NULL, kCGEventOtherMouseDragged, location, button);
    [MFEventTap postCGEvent: draggedEvent];
    CFRelease(draggedEvent);
}

+ (void)handleDeactivationWhileInUseWithCancel:(BOOL)cancelation {
    [ModificationUtility postMouseButton:_fakeDragButtonNumber down:NO];

    /// Give haptic feedback for the completed gesture, if the user enabled it for this outcome.
    ///     `triggerOutcome:` reads config on this run loop and hands the request to the non-blocking
    ///     HID++ worker. We only do this for the successful end, not for cancels.
    if (!cancelation) {
        [HapticsController triggerOutcome:MFHapticsOutcomeFakeDrag];
    }
}

+ (void)suspend {}
+ (void)unsuspend {}

@end
