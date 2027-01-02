/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Disks that hold a ZFS pool which the system did not open (S-PLAT-620).
 * Nothing is mounted then, so the mount table never tells of such a disk;
 * NextBSD's disk arbitration daemon does, through "gw-diskarb pools". */

#ifndef GW_POOL_WATCH_H
#define GW_POOL_WATCH_H

#import <Foundation/Foundation.h>

/* The system's support for pools on removable disks, which only NextBSD
 * has. */
extern NSString *const GWPoolBundlePath;

/* The path of gw-diskarb where the system mounts pools: bundlePath exists and
 * locator, as the toolLocator of GWVolumes, finds the tool.  Else nil. */
NSString *GWPoolWatchTool(NSString *bundlePath, NSString * (^locator)(NSString *name));

/* What an alert about such a disk says.  name may be empty. */
NSString *GWUnopenedPoolTitle(NSString *name);
NSString *GWUnopenedPoolText(void);

@interface GWPoolWatch : NSObject
/* With no tool, a watch never runs anything. */
- (instancetype)initWithTool:(NSString *)tool;
/* How long a pool must stay unopened before it is told of: one that waited
 * for the user to log in may just be being opened. */
@property (nonatomic) NSTimeInterval settleTime;
/* Calls handler on the main thread, once for each time such a disk is
 * connected, with the disk ("da0p1") and its name, "" for none. */
- (void)start:(void (^)(NSString *disk, NSString *name))handler;
- (void)stop;
@end

#endif
