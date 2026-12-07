//
// --------------------------------------------------------------------------
// ScrollOverride.h
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2020
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

/**
    [Dec 2026]
    MMF 3 App-specific settings ideas:
        - (We have years of ideas about this, but I forgot where it all is right now [Dec 2026])
        - Example for native application picker (with recents at the top):
            System Settings > General > Language & Region > Applications → click "+"
*/

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface OverridePanel : NSWindowController <NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSDraggingDestination>
// Because this is a window controller, instances also have a `window` property which doesn't have to be declared here.
+ (OverridePanel *)instance;
- (void)begin;
- (void)end;
@end

NS_ASSUME_NONNULL_END
