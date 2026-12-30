/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Rewind window and the items of the Go menu for Rewind (Views.md
 * section 4.8, S-VIEW-352 to S-VIEW-358). */

#import <AppKit/AppKit.h>

@interface GWRewindWindow : NSObject

/* Puts the Rewind items at the end of goMenu each time it opens, for the
 * folder frontFolder answers then (S-VIEW-352).  The Go menu has one
 * delegate, so the Recent Folders update goes through this one. */
+ (void)attachToGoMenu:(NSMenu *)goMenu frontFolder:(NSString * (^)(void))frontFolder;

/* Rewind is available for folder: it has a snapshot root. */
+ (BOOL)isAvailableForFolder:(NSString *)folder;
/* System Preferences can show the schedule of the user's home folder. */
+ (BOOL)isScheduleAvailable;

/* The one window, made on first use. */
+ (GWRewindWindow *)sharedWindow;
/* Shows the past versions of folder, replacing whatever was shown. */
- (void)showFolder:(NSString *)folder;

@end
