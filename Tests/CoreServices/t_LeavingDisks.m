/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* (S-PLAT-617) A disk that is about to be unmounted: this process lets go
 * of it, and takes up what it did when the disk stays. */

#import "GWEventStream.h"
#import "GWLeavingDisks.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <fcntl.h>
#include <stdlib.h>
#include <unistd.h>

static NSUInteger calls;
static FSEventStreamEventFlags seen;

static void Callback(ConstFSEventStreamRef stream, void *info, size_t count, void *paths,
                     const FSEventStreamEventFlags flags[], const FSEventStreamEventId ids[])
{
  calls++;
  for (size_t i = 0; i < count; i++) {
    seen |= flags[i];
  }
}

static void Spin(NSTimeInterval seconds)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while ([end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:end];
  }
}

static void Touch(NSString *folder, NSString *name)
{
  [@"x" writeToFile:[folder stringByAppendingPathComponent:name]
         atomically:NO
           encoding:NSUTF8StringEncoding
              error:NULL];
}

@interface Closer : NSObject
@end
@implementation Closer
+ (void)closeSoon:(NSNumber *)descriptor
{
  @autoreleasepool {
    [NSThread sleepForTimeInterval:0.3];
    close([descriptor intValue]);
  }
}
@end

/* A folder can stand in for a disk where open files are told by name.  The
 * BSDs tell them by device, which a folder shares with every other file of
 * its file system, so there a small disk in memory is mounted on it, which
 * only root may do. */
static BOOL MakeDisk(NSString *folder)
{
#if defined(__linux__) || defined(_WIN32)
  return YES;
#else
  NSString *command =
      [NSString stringWithFormat:@"PATH=$PATH:/sbin:/usr/sbin; mount -t tmpfs tmpfs '%@' ||"
                                 @" mount_mfs -s 8m swap '%@'",
                                 folder, folder];
  return geteuid() == 0 && system([command UTF8String]) == 0;
#endif
}

#if !defined(__linux__) && !defined(_WIN32)
static BOOL Unmount(NSString *folder)
{
  NSString *command =
      [NSString stringWithFormat:@"PATH=$PATH:/sbin:/usr/sbin; umount '%@'", folder];
  return system([command UTF8String]) == 0;
}
#endif

static FSEventStreamRef Watch(NSString *folder)
{
  FSEventStreamContext context = { 0, NULL, NULL, NULL, NULL };
  FSEventStreamRef stream =
      FSEventStreamCreate(GW_ALLOCATOR_DEFAULT, Callback, &context, GW_CF_ARRAY(@[ folder ]),
                          kFSEventStreamEventIdSinceNow, 0.05,
                          kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagUseCFTypes);
  GWEventStreamSetRecursive(stream, 0);
  FSEventStreamScheduleWithRunLoop(stream, GW_CF_RUNLOOP([NSRunLoop currentRunLoop]),
                                   GW_RUNLOOP_DEFAULT_MODE);
  return stream;
}

static void EndWatch(FSEventStreamRef stream)
{
  FSEventStreamStop(stream);
  FSEventStreamInvalidate(stream);
  FSEventStreamRelease(stream);
}

int main(void)
{
  @autoreleasepool {
    NSFileManager *manager = [NSFileManager defaultManager];
    char made[] = "/tmp/gwleaving-XXXXXX";
    NSString *disk = [NSString stringWithUTF8String:mkdtemp(made)];
    BOOL isDisk = MakeDisk(disk);
    NSString *folder = [disk stringByAppendingPathComponent:@"folder"];
    [manager createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:NULL];

    START_SET("which paths are on the disk")
    PASS(GWPathIsOnDisk(@"/media/a", @"/media/a") && GWPathIsOnDisk(@"/media/a/b", @"/media/a"),
         "the disk and what lies below it");
    PASS(!GWPathIsOnDisk(@"/media/ab", @"/media/a") && !GWPathIsOnDisk(@"/media", @"/media/a"),
         "not a name that starts alike, nor the folder above");
    PASS(!GWDiskIsLeaving(folder), "no disk is leaving at first");
    GWDiskRelease(disk);
    GWDiskRelease(disk);
    GWDiskReturn(disk);
    PASS(GWDiskIsLeaving(folder), "two attempts at once: the first to end does not end the other");
    GWDiskReturn(disk);
    GWDiskReturn(disk);
    PASS(!GWDiskIsLeaving(folder), "both ended");
    END_SET("which paths are on the disk")

    START_SET("change streams")
    if (!isDisk) {
      SKIP("only root can mount a disk to test with")
    }
    FSEventStreamRef stream = Watch(folder);
    PASS(FSEventStreamStart(stream), "a stream on the disk starts");
    Touch(folder, @"one");
    Spin(0.3);
    PASS(calls > 0, "and reports");
    GWDiskRelease(disk);
    PASS(GWDiskWaitUntilReleased(disk, 2), "a released disk has no watch open on it");
    calls = 0;
    Touch(folder, @"two");
    Spin(0.3);
    PASS(calls == 0, "and reports nothing while it leaves");
    seen = 0;
    GWDiskReturn(disk);
    Spin(0.3);
    PASS(calls > 0 && (seen & kFSEventStreamEventFlagMustScanSubDirs) != 0,
         "a disk that stays is looked at anew, for what was missed");
    calls = 0;
    Touch(folder, @"three");
    Spin(0.3);
    PASS(calls > 0, "and watched as before");
    EndWatch(stream);
    END_SET("change streams")

    START_SET("waiting for readers")
    if (!isDisk) {
      SKIP("only root can mount a disk to test with")
    }
    int fd =
        open([[folder stringByAppendingPathComponent:@"one"] fileSystemRepresentation], O_RDONLY);
    PASS(!GWDiskWaitUntilReleased(disk, 0.1), "a file still being read is noticed, not closed");
    [NSThread detachNewThreadSelector:@selector(closeSoon:)
                             toTarget:[Closer class]
                           withObject:@(fd)];
    PASS(GWDiskWaitUntilReleased(disk, 5), "the wait ends once its reader has closed it");
    [manager changeCurrentDirectoryPath:folder];
    GWDiskRelease(disk);
    PASS_EQUAL([manager currentDirectoryPath], @"/", "the working folder leaves the disk");
    GWDiskReturn(disk);
    END_SET("waiting for readers")

#if !defined(__linux__) && !defined(_WIN32)
    START_SET("unmounting a disk that is watched")
    if (!isDisk) {
      SKIP("only root can mount a disk to test with")
    }
    FSEventStreamRef stream = Watch(folder);
    FSEventStreamStart(stream);
    PASS(!Unmount(disk), "a watch keeps the disk busy");
    GWDiskRelease(disk);
    GWDiskWaitUntilReleased(disk, 2);
    PASS(Unmount(disk), "until the disk is released");
    GWDiskReturn(disk);
    EndWatch(stream);
    END_SET("unmounting a disk that is watched")
#endif

    [manager removeItemAtPath:disk error:NULL];
  }
  return 0;
}
