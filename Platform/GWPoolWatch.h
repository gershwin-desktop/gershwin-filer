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

typedef NS_ENUM(NSInteger, GWPoolReason) {
  GWPoolReasonForeign, /* last used on another computer and not ejected there */
  GWPoolReasonDamaged  /* anything else */
};

typedef NS_ENUM(NSInteger, GWPoolChoice) {
  GWPoolChoiceOpenReadOnly,
  GWPoolChoiceEject,
  GWPoolChoiceIgnore
};

/* A disk that was not opened, from the moment it is told of. */
@interface GWUnopenedDisk : NSObject
/* A device's name ("da0p1"). */
@property (nonatomic, readonly, copy) NSString *disk;
/* "" for none. */
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly) GWPoolReason reason;
/* NO once it is unplugged or was opened after all: what the user answers then
 * is not about the disk that has its device's name by now. */
@property (nonatomic, readonly) BOOL waiting;
- (instancetype)initWithDisk:(NSString *)disk name:(NSString *)name reason:(GWPoolReason)reason;
/* The same disk, which could not be opened read-only either. */
- (void)turnOutDamaged;

/* What the alert about it says and offers.  Ignore leaves alone what else is
 * on the disk, othersInUse: a disk from another computer with nothing else on
 * it is opened or ejected. */
- (NSString *)alertTitle;
- (NSString *)alertText;
- (NSArray *)alertChoices:(BOOL)othersInUse;
@end

/* The title of the button for a GWPoolChoice. */
NSString *GWPoolChoiceTitle(GWPoolChoice choice);

@interface GWPoolWatch : NSObject
/* With no tool, a watch never runs anything. */
- (instancetype)initWithTool:(NSString *)tool;
/* How long a pool must stay unopened before it is told of: one that waited
 * for the user to log in may just be being opened. */
@property (nonatomic) NSTimeInterval settleTime;
/* Calls handler on the main thread, once for each time such a disk is
 * connected. */
- (void)start:(void (^)(GWUnopenedDisk *disk))handler;
- (void)stop;
@end

#endif
