/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* gw-diskarb's unmount, eject and open-readonly (S-PLAT-615, S-PLAT-621) against a stand-in for
 * NextBSD's disk arbitration daemon: which disk it asks for, how, and the
 * exit status and reason for each answer. */

#import "Testing.h"
#import <Foundation/Foundation.h>

#if defined(_WIN32)

int main(void)
{
  return 0;
}

#else

#include "../../Tools/DiskArbitration/GWDiskPool.c"
#include "../../Tools/DiskArbitration/GWDiskRequest.c"
#include <sys/stat.h>
#include <unistd.h>

/* What the stand-in knows: the description of each disk by its device name,
 * and whose volume a path lies on. */
static BOOL daemonRuns = YES;
static NSMutableDictionary *disks;
static NSString *diskOfAnyPath;
/* What it was asked last, and what it answers: nil agrees. */
static NSString *asked;
static NSDictionary *dissent;
static void (^pending)(void);
static int objects;

CFStringRef kDADiskDescriptionVolumePathKey = @"path";
CFStringRef kDADiskDescriptionVolumeKindKey = @"kind";
CFStringRef kDADiskDescriptionVolumeNameKey = @"name";

/* Everything the tool gets it must give back once. */
static const void *Handed(id object)
{
  if (object != nil) {
    objects++;
  }
  return [object retain];
}

void CFRelease(CFTypeRef object)
{
  objects--;
  [(id)object release];
}

const void *CFDictionaryGetValue(CFDictionaryRef dictionary, const void *key)
{
  return [(NSDictionary *)dictionary objectForKey:(id)key];
}

CFURLRef CFURLCreateFromFileSystemRepresentation(CFAllocatorRef allocator, const UInt8 *path,
                                                 CFIndex length, Boolean isDirectory)
{
  return Handed([[[NSString alloc] initWithBytes:path length:length
                                        encoding:NSUTF8StringEncoding] autorelease]);
}

Boolean CFURLGetFileSystemRepresentation(CFURLRef url, Boolean resolve, UInt8 *path, CFIndex size)
{
  return snprintf((char *)path, size, "%s", [(NSString *)url UTF8String]) < size;
}

Boolean CFStringGetCString(CFStringRef string, char *text, CFIndex size, CFStringEncoding encoding)
{
  return snprintf(text, size, "%s", [(NSString *)string UTF8String]) < size;
}

CFRunLoopRef CFRunLoopGetCurrent(void)
{
  return NULL;
}

void CFRunLoopRun(void)
{
  pending();
  Block_release(pending);
  pending = nil;
}

void CFRunLoopStop(CFRunLoopRef loop) {}

DASessionRef DASessionCreate(CFAllocatorRef allocator)
{
  return daemonRuns ? Handed(@"session") : NULL;
}

void DASessionScheduleWithRunLoop(DASessionRef session, CFRunLoopRef loop, CFStringRef mode) {}
void DASessionUnscheduleFromRunLoop(DASessionRef session, CFRunLoopRef loop, CFStringRef mode) {}

DADiskRef DADiskCreateFromBSDName(CFAllocatorRef allocator, DASessionRef session, const char *name)
{
  return Handed([NSString stringWithUTF8String:name]);
}

DADiskRef DADiskCreateFromVolumePath(CFAllocatorRef allocator, DASessionRef session, CFURLRef path)
{
  for (NSString *name in disks) {
    if ([[[disks objectForKey:name] objectForKey:@"path"] isEqual:(id)path]) {
      return Handed(name);
    }
  }
  return Handed(diskOfAnyPath);
}

const char *DADiskGetBSDName(DADiskRef disk)
{
  return [(NSString *)disk UTF8String];
}

DADiskRef DADiskCopyWholeDisk(DADiskRef disk)
{
  return Handed([[disks objectForKey:(id)disk] objectForKey:@"whole"]);
}

CFDictionaryRef DADiskCopyDescription(DADiskRef disk)
{
  return Handed([disks objectForKey:(id)disk]);
}

static void Ask(NSString *what, DADiskRef disk, uint32_t options, DADiskUnmountCallback callback,
                void *context)
{
  [asked release];
  asked = [[NSString alloc] initWithFormat:@"%@ %@ %x", what, (id)disk, options];
  pending = Block_copy(^{
    callback(disk, dissent, context);
  });
}

void DADiskUnmount(DADiskRef disk, uint32_t options, DADiskUnmountCallback callback, void *context)
{
  Ask(@"unmount", disk, options, callback, context);
}

void DADiskEject(DADiskRef disk, uint32_t options, DADiskEjectCallback callback, void *context)
{
  Ask(@"eject", disk, options, callback, context);
}

void DADiskMountWithArguments(DADiskRef disk, CFURLRef path, uint32_t options,
                              DADiskMountCallback callback, void *context, CFStringRef arguments[])
{
  NSMutableArray *words = [NSMutableArray array];

  for (int i = 0; arguments != NULL && arguments[i] != NULL; i++) {
    [words addObject:(id)arguments[i]];
  }
  Ask([NSString stringWithFormat:@"mount at %@ with %@ of", (id)path,
                                 [words componentsJoinedByString:@","]],
      disk, options, callback, context);
}

DAReturn DADissenterGetStatus(DADissenterRef dissenter)
{
  return (DAReturn)[[(NSDictionary *)dissenter objectForKey:@"status"] longLongValue];
}

CFStringRef DADissenterGetStatusString(DADissenterRef dissenter)
{
  return [(NSDictionary *)dissenter objectForKey:@"string"];
}

/* Runs request; printed gets what it wrote to descriptor. */
static int CaptureOf(int descriptor, int (^request)(void), NSString **printed)
{
  char text[512];
  FILE *file = tmpfile();
  int kept = dup(descriptor), status;
  size_t length;

  [asked release];
  asked = nil;
  fflush(NULL);
  dup2(fileno(file), descriptor);
  status = request();
  fflush(NULL);
  dup2(kept, descriptor);
  close(kept);
  rewind(file);
  length = fread(text, 1, sizeof(text) - 1, file);
  text[length] = '\0';
  fclose(file);
  if (printed != NULL) {
    *printed = [NSString stringWithUTF8String:text];
  }
  return status;
}

static int Capture(int descriptor, const char *command, NSString *target, int force,
                   NSString **printed)
{
  return CaptureOf(
      descriptor,
      ^int {
        return GWDiskRequest(command, [target UTF8String], force);
      },
      printed);
}

/* The line for a disk with this description. */
static NSString *PoolLine(const char *event, NSString *name, NSDictionary *description)
{
  NSString *printed = nil;

  if (description != nil) {
    [disks setObject:description forKey:name];
  }
  CaptureOf(
      STDOUT_FILENO,
      ^int {
        GWDiskPrintPool(event, (DADiskRef)name);
        return 0;
      },
      &printed);
  [disks removeObjectForKey:name];
  return printed;
}

static int Run(const char *command, NSString *target, int force, NSString **printed)
{
  return Capture(STDERR_FILENO, command, target, force, printed);
}

static NSDictionary *Dissent(int status, NSString *string)
{
  return [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithLongLong:status], @"status",
                                                    string, @"string", nil];
}

int main(void)
{
  @autoreleasepool {
    char folder[] = "/tmp/gw-diskarb.XXXXXX", real[PATH_MAX];
    NSString *mounted, *plain, *link, *printed;

    realpath(mkdtemp(folder), real);
    mounted = [[NSString stringWithUTF8String:real] stringByAppendingPathComponent:@"USB STICK"];
    plain = [[NSString stringWithUTF8String:real] stringByAppendingPathComponent:@"plain"];
    link = [[NSString stringWithUTF8String:real] stringByAppendingPathComponent:@"link"];
    mkdir([mounted UTF8String], 0700);
    mkdir([plain UTF8String], 0700);
    symlink([mounted UTF8String], [link UTF8String]);
    disks = [[NSMutableDictionary alloc] init];
    [disks setObject:@{ @"path" : mounted, @"whole" : @"da0" } forKey:@"da0s1"];
    [disks setObject:@{ @"whole" : @"da0" } forKey:@"da0"];
    [disks setObject:@{ @"path" : @"/", @"whole" : @"ada0" } forKey:@"ada0p2"];
    diskOfAnyPath = @"ada0p2";

    START_SET("which disk")
    PASS(Run("unmount", mounted, 0, NULL) == StatusDone && [asked isEqual:@"unmount da0s1 0"],
         "a mount point names its volume");
    PASS(Run("unmount", link, 0, NULL) == StatusDone && [asked isEqual:@"unmount da0s1 0"],
         "also through a symbolic link");
    PASS(Run("unmount", @"/dev/da0s1", 0, NULL) == StatusDone && [asked isEqual:@"unmount da0s1 0"],
         "so does a device");
    PASS(Run("unmount", mounted, 1, NULL) == StatusDone && [asked isEqual:@"unmount da0s1 80000"],
         "a forced unmount asks for one");
    PASS(Run("eject", mounted, 0, NULL) == StatusDone && [asked isEqual:@"eject da0 0"],
         "an eject is of the whole disk");
    PASS(Run("eject", @"/dev/da0", 0, NULL) == StatusDone && [asked isEqual:@"eject da0 0"],
         "a disk with nothing mounted is ejected by its device");
    END_SET("which disk")

    START_SET("not managed")
    PASS(Run("unmount", plain, 0, &printed) == StatusNotManaged && asked == nil,
         "a folder that is no mount point never stands for the volume it lies on");
    PASS(Run("unmount", @"/tmp/gw-diskarb-none", 0, NULL) == StatusNotManaged && asked == nil,
         "nor does a path that is not there");
    PASS(Run("eject", @"/dev/da7", 0, NULL) == StatusNotManaged && asked == nil,
         "a device that the daemon does not know");
    dissent = Dissent(kDAReturnUnsupported, nil);
    PASS(Run("unmount", mounted, 0, NULL) == StatusNotManaged,
         "a volume that the daemon does not mount");
    PASS(Run("eject", mounted, 0, NULL) == StatusFailed, "a disk that cannot be ejected failed");
    dissent = nil;
    daemonRuns = NO;
    PASS(Run("unmount", mounted, 0, NULL) == StatusNotManaged, "without the daemon, nothing is");
    daemonRuns = YES;
    END_SET("not managed")

    START_SET("the disk that holds a volume")
    PASS(Capture(STDOUT_FILENO, "disk", mounted, 0, &printed) == StatusDone &&
             [printed isEqual:@"da0s1\n"] && asked == nil,
         "a mount point is answered with its disk, and nothing is asked of the disk");
    PASS(Capture(STDOUT_FILENO, "disk", plain, 0, &printed) == StatusNotManaged &&
             [printed length] == 0,
         "a folder that is no mount point has none");
    [disks setObject:@{ @"path" : plain } forKey:@"/somewhere?owner=0"];
    PASS(Capture(STDOUT_FILENO, "disk", plain, 0, &printed) == StatusNotManaged &&
             [printed length] == 0,
         "nor has a mount that is a disk of its own, without a device");
    [disks removeObjectForKey:@"/somewhere?owner=0"];
    END_SET("the disk that holds a volume")

    START_SET("pools that are not mounted (S-PLAT-620)")
    PASS([PoolLine("appeared", @"da1p1", @{ @"kind" : @"zfs", @"name" : @"my tank" })
             isEqual:@"unmounted da1p1 my tank\n"],
         "a pool that appears without a mount point, with its name");
    PASS([PoolLine("appeared", @"da1p1", @{ @"kind" : @"zfs" }) isEqual:@"unmounted da1p1 \n"],
         "or without one");
    PASS([PoolLine("appeared", @"da1p1", @{ @"kind" : @"zfs", @"name" : @"a\ngone da0" })
             isEqual:@"unmounted da1p1 a\n"],
         "a name cannot make a line of its own");
    PASS([PoolLine("appeared", @"da1p1", (@{ @"kind" : @"zfs", @"path" : mounted }))
             isEqual:@"mounted da1p1\n"] &&
             [PoolLine("changed", @"da1p1", (@{ @"kind" : @"zfs", @"path" : mounted }))
                 isEqual:@"mounted da1p1\n"],
         "a mounted one is said to be, also when that comes later");
    PASS([PoolLine(
             "appeared", @"da1p1",
             (@{ @"kind" : @"zfs", @"name" : @"my tank", @"DAVolumeMountRefusal" : @"foreign" }))
             isEqual:@"foreign da1p1 my tank\n"],
         "one that was last used on another computer is told from");
    PASS([PoolLine("appeared", @"da1p1",
                   (@{ @"kind" : @"zfs", @"DAVolumeMountRefusal" : @"unhealthy" }))
             isEqual:@"damaged da1p1 \n"] &&
             [PoolLine("appeared", @"da1p1",
                       (@{ @"kind" : @"zfs", @"DAVolumeMountRefusal" : @"something new" }))
                 isEqual:@"damaged da1p1 \n"],
         "one that could not be mounted for any other reason, also an unknown one");
    PASS(
        [PoolLine(
            "changed", @"da1p1",
            (@{ @"kind" : @"zfs", @"name" : @"a\ngone da0", @"DAVolumeMountRefusal" : @"foreign" }))
            isEqual:@"foreign da1p1 a\n"],
        "also when the daemon tried only later");
    PASS([PoolLine("appeared", @"da1p1",
                   (@{ @"kind" : @"zfs", @"path" : mounted, @"DAVolumeMountRefusal" : @"foreign" }))
             isEqual:@"mounted da1p1\n"],
         "but not when it is mounted after all");
    PASS([PoolLine("appeared", @"da1p1",
                   (@{ @"kind" : @"msdos", @"DAVolumeMountRefusal" : @"foreign" })) length] == 0,
         "and never of a disk without a pool");
    PASS([PoolLine("changed", @"da1p1", @{ @"kind" : @"zfs" }) length] == 0,
         "one that is unmounted later says nothing");
    PASS([PoolLine("appeared", @"da1p1", @{ @"kind" : @"msdos", @"name" : @"USB" }) length] == 0 &&
             [PoolLine("appeared", @"da1", @{ @"whole" : @"da1" }) length] == 0 &&
             [PoolLine("changed", @"da1p1", @{ @"kind" : @"ufs", @"path" : mounted }) length] == 0,
         "nor does a disk without a pool");
    PASS([PoolLine("appeared", @"/Volumes/x?owner=0", @{ @"kind" : @"zfs" }) length] == 0,
         "nor a mount that is a disk of its own");
    PASS([PoolLine("disappeared", @"da1p1", nil) isEqual:@"gone da1p1\n"], "a disk that is gone");
    PASS(objects == 0, "every object of the library is given back");
    END_SET("pools that are not mounted (S-PLAT-620)")

    START_SET("opening a pool read-only (S-PLAT-621)")
    [disks setObject:@{ @"kind" : @"zfs", @"whole" : @"da2" } forKey:@"da2p1"];
    [disks setObject:@{ @"kind" : @"msdosfs", @"whole" : @"da2" } forKey:@"da2p2"];
    PASS(Run("open-readonly", @"/dev/da2p1", 0, NULL) == StatusDone &&
             [asked isEqual:@"mount at (null) with force,ro of da2p1 0"],
         "a pool is opened by force and always read-only, where the daemon likes");
    PASS(Run("open-readonly", @"/dev/da2p2", 0, NULL) == StatusNotManaged && asked == nil,
         "nothing but a pool is");
    PASS(Run("open-readonly", @"/dev/da7", 0, NULL) == StatusNotManaged && asked == nil,
         "nor a disk that is gone");
    dissent = Dissent(unixError(EIO), nil);
    PASS(Run("open-readonly", @"/dev/da2p1", 0, &printed) == StatusFailed && [printed length] > 0,
         "one that cannot be opened failed");
    dissent = nil;
    for (NSString *what in @[ @"unmount", @"eject" ]) {
      Run([what UTF8String], @"/dev/da2p1", 0, NULL);
      PASS([asked rangeOfString:@"mount at"].location == NSNotFound, "%s forces nothing open",
           [what UTF8String]);
    }
    [disks removeObjectForKey:@"da2p1"];
    [disks removeObjectForKey:@"da2p2"];
    PASS(objects == 0, "every object of the library is given back");
    END_SET("opening a pool read-only (S-PLAT-621)")

    START_SET("answers")
    dissent = Dissent(kDAReturnBusy, nil);
    PASS(Run("unmount", mounted, 0, NULL) == StatusBusy, "a volume in use");
    dissent = Dissent(unixError(EBUSY), nil);
    PASS(Run("eject", mounted, 0, NULL) == StatusBusy,
         "in use, as the error of the failed system call");
    dissent = Dissent(unixError(EPERM), nil);
    PASS(Run("unmount", mounted, 0, &printed) == StatusFailed &&
             [printed rangeOfString:@(strerror(EPERM))].location != NSNotFound,
         "another system error fails with its text");
    dissent = Dissent(kDAReturnNotPermitted, @"The disk is being copied.");
    PASS(Run("unmount", mounted, 0, &printed) == StatusFailed &&
             [printed hasSuffix:@"The disk is being copied.\n"],
         "a refusal fails with the reason an application gave");
    dissent = Dissent(kDAReturnSuccess, nil);
    PASS(Run("unmount", mounted, 0, NULL) == StatusDone, "an answer that says success is one");
    dissent = nil;
    PASS(objects == 0, "every object of the library is given back");
    END_SET("answers")

    [[NSFileManager defaultManager] removeItemAtPath:[NSString stringWithUTF8String:real]
                                               error:NULL];
  }
  return 0;
}

#endif
