
//
// --------------------------------------------------------------------------
// SmoothScroll.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2019
// Licensed under MIT
// --------------------------------------------------------------------------
//

#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>
//#import <HIServices/AXUIElement.h>

#import "SmoothScroll.h"
#import "ScrollUtility.h"

#import "AppDelegate.h"
#import "ScrollModifiers.h"
#import "ConfigFileInterface_App.h"

#import "DeviceManager.h"
#import "Utility_Helper.h"
#import "../Touch/TouchSimulator.h"

#import "SharedUtility.h"

@implementation SmoothScroll

#pragma mark - Globals

#pragma mark parameters

// wheel phase
static int64_t  _pxStepSize;
static double   _msPerStep;
static double   _accelerationForScrollBuffer;
// momentum phase
static double   _frictionCoefficient;
static double   _frictionDepth;
static int      _nOfOnePixelScrollsMax;
// objects
static CVDisplayLinkRef _displayLink;

#pragma mark dynamic vars

// any phase
static MFDisplayLinkPhase _displayLinkPhase;
static int _pxToScrollThisFrame;
static double _linesToScroll; // Fraction of a line that is left over from previous frames
//static int _previousPhase; // which phase was active the last time that displayLinkCallback was called. Used to compute artificial scroll phases
static CGDirectDisplayID _displayUnderMousePointer; // The display that `_displayLink` was last linked to. `kCGNullDirectDisplay` if that hasn't happened, yet
// linear phase
static int      _pxScrollBuffer;
static double   _msLeftForScroll;
// momentum phase
static double   _pxPerMsVelocity;
static int      _onePixelScrollsCounter;
// scroll phase
static BOOL     _scrollGestureIsActive; // YES after sending an event with phase `kCGScrollPhaseBegan`, until `endScrollGesture()` is called

#pragma mark - Interface

static void endScrollGesture(void);

static void createDisplayLink() {
    if (_displayLink == nil) {
        CVDisplayLinkCreateWithActiveCGDisplays(&_displayLink);
        CVDisplayLinkSetOutputCallback(_displayLink, displayLinkCallback, nil);
    }
}

+ (void)load_Manual {
    [SmoothScroll start];
    [SmoothScroll stop];
    createDisplayLink();
}

/// Consider calling [ScrollControl resetDynamicGlobals] to reset not only SmoothScroll specific globals.
+ (void)resetDynamicGlobals {
    _displayLinkPhase                   =   kMFPhaseStart; // kMFPhaseNone;
    _pxToScrollThisFrame                =   0;
    _linesToScroll                      =   0;
    _pxScrollBuffer                     =   0;
    _msLeftForScroll                    =   0;
    _pxPerMsVelocity                    =   0;
    _onePixelScrollsCounter             =   0;
    
//    [ScrollUtility resetConsecutiveTicksAndSwipes]; // MARK: Put this here, because it fixes problem with magnification scrolling. I feel like this might lead to issues. UPDATE: Yep, this breaks fast scrolling. I disabled it now and magnifications scrolling still seems to work.
    // TODO: Delete this if no problems occur.
    _isScrolling = false;
}

+ (void)configureWithParameters:(NSDictionary *)params {
    _pxStepSize                         =   [[params objectForKey:@"pxPerStep"] intValue];
    _msPerStep                          =   [[params objectForKey:@"msPerStep"] intValue];
    _frictionCoefficient                =   [[params objectForKey:@"friction"] floatValue];
    _frictionDepth                      =   [[params objectForKey:@"frictionDepth"] floatValue];
    _accelerationForScrollBuffer         =   [[params objectForKey:@"acceleration"] floatValue];
    _nOfOnePixelScrollsMax              =   [[params objectForKey:@"onePixelScrollsLimit"] intValue]; // After opl+1 frames of only scrolling 1 pixel, scrolling stops. Should probably change code to stop after opl frames.
}

static BOOL _isScrolling = NO;
+ (BOOL)isScrolling {
    return _isScrolling;
}
static BOOL _hasStarted;
+ (BOOL)hasStarted {
    return _hasStarted;
}
+ (void)start {
    if (_hasStarted) {
        return;
    }
    
    _hasStarted = YES;
    [SmoothScroll resetDynamicGlobals];
    CGDisplayRemoveReconfigurationCallback(Handle_displayReconfiguration, NULL); // don't know if necesssary
    CGDisplayRegisterReconfigurationCallback(Handle_displayReconfiguration, NULL);
}
+ (void)stop {
    if (!_hasStarted) {
        return;
    }
    
    _hasStarted = NO;
    _isScrolling = NO;
    CVDisplayLinkStop(_displayLink);
    endScrollGesture();
    CGDisplayRemoveReconfigurationCallback(Handle_displayReconfiguration, NULL);
}

#pragma mark - Run Loop

+ (void)handleInput:(CGEventRef)event info:(NSDictionary * _Nullable)info {
    
    long long scrollDeltaAxis1 = CGEventGetIntegerValueField(event, kCGScrollWheelEventDeltaAxis1);

    // Update global vars
    
    _isScrolling = YES;
    
    // Reset _pixelScrollQueue and related values if appropriate
    if (ScrollUtility.scrollDirectionDidChange) { // Why are we resetting what we are resetting?
        _pxScrollBuffer = 0;
        _pxToScrollThisFrame = 0;
        _pxPerMsVelocity = 0;
    }
    // TODO: Commenting this out might cause weird behaviour. Think about what this actually does.
//    if (_scrollPhase != kMFPhaseLinear) { // Why are we resetting what we are resetting?
//        _onePixelScrollsCounter =   0;
//        _pxPerMsVelocity        =   0;
//        _pxScrollBuffer       =   0;
//    }
  
//        // Apply fast scroll to _pxStepSize
    long long pxStepSizeWithFastScrollApplied = _pxStepSize;
//    if (ScrollUtility.consecutiveScrollSwipeCounter >= ScrollControl.fastScrollThreshold_inSwipes
//        && ScrollUtility.consecutiveScrollTickCounter >= ScrollControl.scrollSwipeThreshold_inTicks) {
//        pxStepSizeWithFastScrollApplied = _pxStepSize * pow(ScrollControl.fastScrollExponentialBase, ((int32_t)ScrollUtility.consecutiveScrollSwipeCounter - ScrollControl.fastScrollThreshold_inSwipes + 1));
//    }
//
    // Apply scroll wheel input to _pxScrollBuffer
    _msLeftForScroll = _msPerStep;
//    _msLeftForScroll = 1 / (_pxPerMSBaseSpeed / _pxStepSize);
    if (scrollDeltaAxis1 > 0) {
        _pxScrollBuffer += pxStepSizeWithFastScrollApplied * ScrollControl.scrollDirection;
    } else if (scrollDeltaAxis1 < 0) {
        _pxScrollBuffer -= pxStepSizeWithFastScrollApplied * ScrollControl.scrollDirection;
    } else {
        NSLog(@"scrollDeltaAxis1 is 0. This shouldn't happen.");
    }
    
    // Apply acceleration to _pxScrollBuffer
    if (ScrollUtility.consecutiveScrollTickCounter != 0) {
        _pxScrollBuffer = _pxScrollBuffer * _accelerationForScrollBuffer;
    }
    
#if DEBUG
//    if (ScrollUtility.consecutiveScrollTickCounter == 0) {
//        NSLog(@"tick: %d", ScrollUtility.consecutiveScrollTickCounter);
//        NSLog(@"swip: %d", ScrollUtility.consecutiveScrollSwipeCounter);
//    }
#endif
    
    // Apply fast scroll to _pxScrollBuffer
    int fastScrollThresholdDelta = ScrollUtility.consecutiveScrollSwipeCounter - ScrollControl.fastScrollThreshold_inSwipes;
    if (fastScrollThresholdDelta >= 0) {
        //&& ScrollUtility.consecutiveScrollTickCounter >= ScrollControl.scrollSwipeThreshold_inTicks) {
        _pxScrollBuffer = _pxScrollBuffer * ScrollControl.fastScrollFactor * pow(ScrollControl.fastScrollExponentialBase, ((int32_t)fastScrollThresholdDelta));
    }
    
#if DEBUG
//    NSLog(@"buff: %d", _pxScrollBuffer);
//    NSLog(@"--------------");
#endif
    
    // Start displaylink and stuff
    
    // Update scroll phase
    _displayLinkPhase = kMFPhaseStart;
    
    if (ScrollUtility.consecutiveScrollTickCounter == 0) {
        if (ScrollUtility.mouseDidMove) {
            // Set diplaylink to the display that is actally being scrolled - not sure if this is necessary, because having the displaylink at 30fps on a 30fps display looks just as horrible as having the display link on 60fps, if not worse
            @try {
                setDisplayLinkToDisplayUnderMousePointer(event);
            } @catch (NSException *e) {
                NSLog(@"Error while trying to set display link to display under mouse pointer: %@", [e reason]);
            }
        }
        while (CVDisplayLinkIsRunning(_displayLink) == NO) {
            // Executing this on _scrollQueue (like the rest of this function) leads to `CVDisplayLinkStart()` failing sometimes. Once it has failed it will fail over and over again, taking a few minutes or so to start working again, if at all.
            // Solution: I have no idea why, but executing on the main queue does the trick! ^^
            // This actually still occurs sometimes after waking the computer from sleep. It fails over and over with the return code -6661 = kCVReturnInvalidArgument
            dispatch_sync(dispatch_get_main_queue(), ^{
                
                if (_displayLink == nil) { // Hopefully prevent the error where it fails with kCVReturnInvalidArgument
                    createDisplayLink();
                }
                
                CVReturn rt = CVDisplayLinkStart(_displayLink);
                if (rt != kCVReturnSuccess) {
                    NSLog(@"Failed to start displayLink. Trying again.");
                    NSLog(@"Error code: %d", rt);
                }
            });
        }
    }
}

static CVReturn displayLinkCallback(CVDisplayLinkRef displayLink, const CVTimeStamp *inNow, const CVTimeStamp *inOutputTime, CVOptionFlags flagsIn, CVOptionFlags *flagsOut, void *displayLinkContext) {
    
    double msSinceLastFrame = CVDisplayLinkGetActualOutputVideoRefreshPeriod(_displayLink) * 1000;
    //    CVTime msBetweenFramesNominal = CVDisplayLinkGetNominalOutputVideoRefreshPeriod(_displayLink);
    //    msSinceLastFrame =
    //    ( ((double)msBetweenFramesNominal.timeValue) / ((double)msBetweenFramesNominal.timeScale) ) * 1000;
    
#if DEBUG
//    if (msSinceLastFrame != 16.674562) {
//        NSLog(@"frameTimeSpike: %fms", msSinceLastFrame);
//    }
#endif
    
    
# pragma mark Linear Phase
    
    if (_displayLinkPhase == kMFPhaseLinear || _displayLinkPhase == kMFPhaseStart) {
        
        _pxToScrollThisFrame = round( (_pxScrollBuffer/_msLeftForScroll) * msSinceLastFrame );
        
        if (_msLeftForScroll == 0.0) { // Diving by zero yields infinity, we don't want that.
            NSLog(@"_msLeftForScroll was 0.0");
            _pxToScrollThisFrame = _pxScrollBuffer; // TODO: But it happens sometimes - check if this handles that situation well
        }

        _pxScrollBuffer   -=  _pxToScrollThisFrame;
        _msLeftForScroll    -=  msSinceLastFrame;
        
        // Entering momentum phase
        if (_msLeftForScroll <= 0 || _pxScrollBuffer == 0) { // TODO: Is `_pxScrollBuffer == 0` necessary? Do the conditions for entering momentum phase make sense?
            _msLeftForScroll    =   0; // TODO: Is this necessary?
            _pxScrollBuffer   =   0; // What about this? This stuff isn't used in momentum phase and should get reset elsewhere efore getting used again
            
            _displayLinkPhase = kMFPhaseMomentum;
            _pxPerMsVelocity = (_pxToScrollThisFrame / msSinceLastFrame);
        }
    }
    
# pragma mark Momentum Phase
    
    else if (_displayLinkPhase == kMFPhaseMomentum) {
        
        _pxToScrollThisFrame = round(_pxPerMsVelocity * msSinceLastFrame);
        double oldVel = _pxPerMsVelocity;
        double newVel = oldVel - [SharedUtility signOf:oldVel] * pow(fabs(oldVel), _frictionDepth) * (_frictionCoefficient/100) * msSinceLastFrame;
        _pxPerMsVelocity = newVel;
        if ( ((newVel < 0) && (oldVel > 0)) || ((newVel > 0) && (oldVel < 0)) ) {
            _pxPerMsVelocity = 0;
        }
        if (_pxToScrollThisFrame == 0 || _pxPerMsVelocity == 0) {
            _displayLinkPhase = kMFPhaseEnd;
        }
        if (abs(_pxToScrollThisFrame) == 1) {
            _onePixelScrollsCounter += 1;
            if (_onePixelScrollsCounter > _nOfOnePixelScrollsMax) { // I think using > instead of >= might put the actual maximum at _nOfOnePixelScrollsMax + 1.
                _displayLinkPhase = kMFPhaseEnd;
            }
        }
    }
    
# pragma mark Send Event
    
    if (ScrollModifiers.magnificationScrolling) {
        [ScrollModifiers handleMagnificationScrollWithAmount:_pxToScrollThisFrame/800.0];
    } else {
        CGEventRef scrollEvent = CGEventCreateScrollWheelEvent(ScrollControl.eventSource, kCGScrollEventUnitPixel, 1, 0);
        // CGEventSourceSetPixelsPerLine(_eventSource, 1);
        // it might be a cool idea to diable scroll acceleration and then try to make the scroll events line based (kCGScrollEventUnitPixel)
        
        // Setting event phases
        
//        if (_scrollPhase >= kMFPhaseMomentum) {
//            CGEventSetIntegerValueField(scrollEvent, kCGScrollWheelEventScrollPhase, _scrollPhase >> 1); // shifting bits so that values match up with appropriate NSEventPhase values.
//        } else {
//            CGEventSetIntegerValueField(scrollEvent, kCGScrollWheelEventScrollPhase, _scrollPhase);
//        }
        
        // Native menus (NSMenu, used by <select> popups in browsers) scroll by one _item_ per pixel if a pixel-based event has no phase. With phases, they scroll by pixels, like for a trackpad.
        // Horizontal events don't get a phase, so that they can't trigger swiping between pages.
        
        CGScrollPhase scrollPhase = 0;
        if (ScrollModifiers.horizontalScrolling) {
            endScrollGesture();
        } else if (_pxToScrollThisFrame != 0) {
            scrollPhase = _scrollGestureIsActive ? kCGScrollPhaseChanged : kCGScrollPhaseBegan;
            _scrollGestureIsActive = YES;
        }
        CGEventSetIntegerValueField(scrollEvent, kCGScrollWheelEventScrollPhase, scrollPhase);
        CGEventSetIntegerValueField(scrollEvent, kCGScrollWheelEventMomentumPhase, 0);
        
        // Set scrollDelta
        
        // Carry fractions of a line over to the next frame. Otherwise, apps that scroll by lines, such as terminals, don't move at all during slow scrolling, especially at high refresh rates.
        // macOS uses about 10 pixels per line for trackpads.
        _linesToScroll += _pxToScrollThisFrame / 10.0;
        int64_t linesToScrollThisFrame = trunc(_linesToScroll);
        _linesToScroll -= linesToScrollThisFrame;
        
        if (ScrollModifiers.horizontalScrolling == FALSE) {
            CGEventSetIntegerValueField(scrollEvent, kCGScrollWheelEventDeltaAxis1, linesToScrollThisFrame);
            CGEventSetIntegerValueField(scrollEvent, kCGScrollWheelEventPointDeltaAxis1, _pxToScrollThisFrame);
        } else {
            CGEventSetIntegerValueField(scrollEvent, kCGScrollWheelEventDeltaAxis2, linesToScrollThisFrame);
            CGEventSetIntegerValueField(scrollEvent, kCGScrollWheelEventPointDeltaAxis2, _pxToScrollThisFrame);
        }
        
        // Post event
        
        if (_pxToScrollThisFrame != 0) {
            CGEventPost(kCGSessionEventTap, scrollEvent);
        }
        CFRelease(scrollEvent);
        
    ////     set phases
    ////         the native "scrollPhase" is roughly equivalent to my "wheelPhase"
    //
    //    CGEventSetIntegerValueField(scrollEvent, kCGScrollWheelEventMomentumPhase, kCGMomentumScrollPhaseNone);
    //
    //
    //
    //    NSLog(@"intern scrollphase: %d", _scrollPhase);
    //    if (_scrollPhase == kMFWheelPhase) {
    //        if (_previousPhase == kMFWheelPhase) {
    //                CGEventSetIntegerValueField(scrollEvent, kCGScrollWheelEventScrollPhase, 2);
    //        } else {
    //                CGEventSetIntegerValueField(scrollEvent, kCGScrollWheelEventScrollPhase, 1);
    //        }
    //    }
    //    if (_scrollPhase == kMFMomentumPhase) {
    //        CGEventSetIntegerValueField(scrollEvent, kCGScrollWheelEventScrollPhase, 2);
    //    }
    //
    ////    NSLog(@"scrollPhase: %lld", CGEventGetIntegerValueField(scrollEvent, kCGScrollWheelEventScrollPhase));
    ////    NSLog(@"momentumPhase: %lld \n", CGEventGetIntegerValueField(scrollEvent, kCGScrollWheelEventMomentumPhase));
    //
        
    }
    
#pragma mark Other
    
    if (_displayLinkPhase == kMFPhaseStart) {
        _displayLinkPhase = kMFPhaseLinear;
    }
    else if (_displayLinkPhase == kMFPhaseEnd) {
        endScrollGesture();
        [SmoothScroll resetDynamicGlobals];
        CVDisplayLinkStop(displayLink);
        return 0;
    }
    return 0;
}


#pragma mark - Utility functions

#pragma mark scroll phase

/// Tell apps that the current scroll gesture is over. Does nothing if there is none.
static void endScrollGesture() {
    if (!_scrollGestureIsActive) return;
    _scrollGestureIsActive = NO;
    
    CGEventRef event = CGEventCreateScrollWheelEvent(ScrollControl.eventSource, kCGScrollEventUnitPixel, 1, 0);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventScrollPhase, kCGScrollPhaseEnded);
    CGEventPost(kCGSessionEventTap, event);
    CFRelease(event);
}

#pragma mark display link

// TODO: What does this do? Is this necessary?
static void Handle_displayReconfiguration(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *userInfo) {
    if ( (flags & kCGDisplayAddFlag) || (flags & kCGDisplayRemoveFlag) ) {
        NSLog(@"display added / removed");
        CVDisplayLinkStop(_displayLink);
        endScrollGesture();
        CVDisplayLinkRelease(_displayLink);
        CVDisplayLinkCreateWithActiveCGDisplays(&_displayLink);
        CVDisplayLinkSetOutputCallback(_displayLink, displayLinkCallback, nil);
        _displayUnderMousePointer = kCGNullDirectDisplay;
    }
}
static void setDisplayLinkToDisplayUnderMousePointer(CGEventRef event) {
    
    CGPoint mouseLocation = CGEventGetLocation(event);
    CGDirectDisplayID newDisplaysUnderMousePointer[2];
    uint32_t matchingDisplayCount;
    CGGetDisplaysWithPoint(mouseLocation, 2, newDisplaysUnderMousePointer, &matchingDisplayCount);
    // TODO: Check if this is slow. If so, check if there's a dedicated way for getting the active display. If so, consider using that instead of CGGetDisplaysWithPoint().
    
    if (matchingDisplayCount >= 1) {
        if (newDisplaysUnderMousePointer[0] != _displayUnderMousePointer) {
            _displayUnderMousePointer = newDisplaysUnderMousePointer[0];
            //sets dsp to the master display if _displayUnderMousePointer is part of the mirror set
            CGDirectDisplayID dsp = CGDisplayPrimaryDisplay(_displayUnderMousePointer);
            CVDisplayLinkSetCurrentCGDisplay(_displayLink, dsp);
        }
    } else if (matchingDisplayCount > 1) {
        NSLog(@"more than one display for current mouse position");
        
    } else if (matchingDisplayCount == 0) {
        NSException *e = [NSException exceptionWithName:NSInternalInconsistencyException reason:@"there are 0 diplays under the mouse pointer" userInfo:NULL];
        @throw e;
    }
}

@end
