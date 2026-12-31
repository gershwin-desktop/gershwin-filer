/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLeavingDisks.h"
#import "GWEventBackend.h"

#include <limits.h>
#include <sys/stat.h>
#include <unistd.h>

NSString *const GWDiskWillLeaveNotification = @"GWDiskWillLeaveNotification";
NSString *const GWDiskStaysNotification = @"GWDiskStaysNotification";
NSString *const GWDiskPathKey = @"path";

/* The mount points leaving, as often as they were released. */
static NSCountedSet *LeavingDisks(void)
{
  static NSCountedSet *disks;
  @synchronized([NSFileManager class]) {
    if (disks == nil) {
      disks = [[NSCountedSet alloc] init];
    }
  }
  return disks;
}

/* Read without the lock: readers ask for every file, and nearly always no
 * disk is leaving. */
static int LeavingCount;

BOOL GWPathIsOnDisk(NSString *path, NSString *mountPoint)
{
  if ([path length] == 0 || [mountPoint length] == 0) {
    return NO;
  }
  return [path isEqualToString:mountPoint] || [mountPoint isEqualToString:@"/"] ||
         [path hasPrefix:[mountPoint stringByAppendingString:@"/"]];
}

BOOL GWDiskIsLeaving(NSString *path)
{
  if (__atomic_load_n(&LeavingCount, __ATOMIC_SEQ_CST) == 0) {
    return NO;
  }
  NSCountedSet *disks = LeavingDisks();
  @synchronized(disks) {
    for (NSString *disk in disks) {
      if (GWPathIsOnDisk(path, disk)) {
        return YES;
      }
    }
  }
  return NO;
}

#if !defined(_WIN32)
/* The process's own working folder keeps a disk busy like an open file. */
static void LeaveWorkingFolder(NSString *mountPoint)
{
  NSString *folder = [[NSFileManager defaultManager] currentDirectoryPath];
  if (GWPathIsOnDisk(folder, mountPoint)) {
    [[NSFileManager defaultManager] changeCurrentDirectoryPath:@"/"];
  }
}
#endif

void GWDiskRelease(NSString *mountPoint)
{
  if ([mountPoint length] == 0) {
    return;
  }
  NSCountedSet *disks = LeavingDisks();
  @synchronized(disks) {
    [disks addObject:mountPoint];
    __atomic_add_fetch(&LeavingCount, 1, __ATOMIC_SEQ_CST);
  }
#if !defined(_WIN32)
  LeaveWorkingFolder(mountPoint);
#endif
  GWEventStreamsFollowLeavingDisks(mountPoint);
}

void GWDiskReturn(NSString *mountPoint)
{
  NSCountedSet *disks = LeavingDisks();
  @synchronized(disks) {
    if ([disks countForObject:mountPoint] == 0) {
      return;
    }
    [disks removeObject:mountPoint];
    __atomic_sub_fetch(&LeavingCount, 1, __ATOMIC_SEQ_CST);
  }
  GWEventStreamsFollowLeavingDisks(mountPoint);
}

@interface GWDiskNotice : NSObject
@end

@implementation GWDiskNotice
+ (void)post:(NSArray *)notice
{
  [[NSNotificationCenter defaultCenter]
      postNotificationName:[notice objectAtIndex:0]
                    object:nil
                  userInfo:@{ GWDiskPathKey : [notice objectAtIndex:1] }];
}
@end

NSArray *GWEventStreamModes(void)
{
  /* The two of AppKit by their text: this framework does not link it. */
  return @[ NSDefaultRunLoopMode, @"NSModalPanelRunLoopMode", @"NSEventTrackingRunLoopMode" ];
}

void GWDiskTell(NSString *notice, NSString *mountPoint)
{
  if ([mountPoint length] == 0) {
    return;
  }
  if ([NSThread isMainThread]) {
    [GWDiskNotice post:@[ notice, mountPoint ]];
    return;
  }
  [GWDiskNotice performSelectorOnMainThread:@selector(post:)
                                 withObject:@[ notice, mountPoint ]
                              waitUntilDone:YES
                                      modes:GWEventStreamModes()];
}

#if !defined(_WIN32)
/* Between two looks at the descriptors. */
static const NSTimeInterval LookInterval = 0.05;

/* Whether one of this process's descriptors is a file or folder on the
 * disk. */
static BOOL HasOpenFileOn(NSString *mountPoint)
{
#if defined(__linux__)
  /* By name, which asks no file system for anything. */
  NSFileManager *manager = [NSFileManager defaultManager];
  for (NSString *entry in [manager contentsOfDirectoryAtPath:@"/proc/self/fd" error:NULL]) {
    NSString *open =
        [manager pathContentOfSymbolicLinkAtPath:[@"/proc/self/fd/" stringByAppendingString:entry]];
    if (GWPathIsOnDisk(open, mountPoint)) {
      return YES;
    }
  }
  return NO;
#else
  struct stat disk, file;
  if (stat([mountPoint fileSystemRepresentation], &disk) != 0) {
    return NO;
  }
  int limit = getdtablesize();
  for (int fd = 0; fd < limit; fd++) {
    if (fstat(fd, &file) == 0 && file.st_dev == disk.st_dev &&
        (S_ISREG(file.st_mode) || S_ISDIR(file.st_mode))) {
      return YES;
    }
  }
  return NO;
#endif
}
#endif

BOOL GWDiskWaitUntilReleased(NSString *mountPoint, NSTimeInterval seconds)
{
#if defined(_WIN32)
  return YES;
#else
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while (HasOpenFileOn(mountPoint)) {
    if ([limit timeIntervalSinceNow] <= 0) {
      return NO;
    }
    if ([NSThread isMainThread]) {
      /* The streams of the main thread close their watches from its loop. */
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                               beforeDate:[NSDate dateWithTimeIntervalSinceNow:LookInterval]];
    }
    else {
      [NSThread sleepForTimeInterval:LookInterval];
    }
  }
  return YES;
#endif
}
