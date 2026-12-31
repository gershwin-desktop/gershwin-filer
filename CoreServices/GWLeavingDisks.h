/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Letting go of a disk before it is unmounted (S-PLAT-617).  Whoever is
 * about to unmount a disk says so here; everything in the process that
 * keeps something open on it lets go, so the application is never what
 * keeps the disk busy.  Nothing is closed behind the back of whoever opened
 * it: watches are closed by their own streams, readers stop by asking
 * GWDiskIsLeaving, and the caller waits until the last descriptor is
 * closed.  All calls may be made from any thread. */

#import <Foundation/Foundation.h>

/* Posted on the main thread, the mount point under GWDiskPathKey: the disk
 * is about to be unmounted; and, when that failed, it stays after all. */
extern NSString *const GWDiskWillLeaveNotification;
extern NSString *const GWDiskStaysNotification;
extern NSString *const GWDiskPathKey;

/* Whether path is mountPoint or lies below it. */
BOOL GWPathIsOnDisk(NSString *path, NSString *mountPoint);

/* The disk mounted at mountPoint is about to go: change streams on it close
 * their watches until GWDiskReturn.  Calls nest. */
void GWDiskRelease(NSString *mountPoint);
/* The attempt is over, whether the disk went or not: the streams watch
 * again and ask for a full look at what they missed. */
void GWDiskReturn(NSString *mountPoint);
/* Whether path lies on a disk that is about to go.  Whoever reads many
 * files asks between two of them and stops. */
BOOL GWDiskIsLeaving(NSString *path);

/* Posts one of the notices and waits until all who listen have acted. */
void GWDiskTell(NSString *notice, NSString *mountPoint);

/* Waits until this process has nothing open on the disk any more, at most
 * seconds.  NO when something still is.  Only for local disks: a server
 * that stopped answering would hold the call. */
BOOL GWDiskWaitUntilReleased(NSString *mountPoint, NSTimeInterval seconds);
