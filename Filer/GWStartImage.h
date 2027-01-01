/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Sets the ISO image the loader starts from after the next restart. The
 * menu item is offered only for an image that passes the checks, and the
 * checks run when the item's context menu is built, never when the item
 * is only listed. */

#import <AppKit/AppKit.h>

@interface GWStartImage : NSObject

/* The item for a context menu, nil unless paths names one image that can
 * be the start image of this computer. */
+ (NSMenuItem *)menuItemForPaths:(NSArray *)paths;

/* The menu item's action: writes the boot file through the administrator. */
- (void)setStartImage:(NSMenuItem *)sender;

@end

/* The administrator side of the menu item, run without any window
 * (--set-start-image PATH). It checks the image again, as root, before the
 * boot file is written. The exit status. */
int GWStartImageHelperMain(const char *path);
