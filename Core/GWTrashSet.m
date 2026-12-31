/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWTrashSet.h"
#import "GWAskWithin.h"
#import "GWFileCopier.h"
#import <GWCoreServices/GWPaths.h>

#include <limits.h>
#include <stdlib.h>
#include <string.h>

@implementation GWTrashDisk

+ (instancetype)diskAtPath:(NSString *)path keepsTrash:(BOOL)keepsTrash
{
  GWTrashDisk *disk = [[self alloc] init];
  disk->_path = [path copy];
  disk->_keepsTrash = keepsTrash;
  return disk;
}

@end

/* path with its links followed as far as it exists: the Trash may still
 * have to be made. */
static NSString *RealPathOfExisting(NSString *path)
{
  char resolved[PATH_MAX];
  while (!GWIsRootFolder(path)) {
    if (realpath([path fileSystemRepresentation], resolved) != NULL) {
      return [[NSFileManager defaultManager] stringWithFileSystemRepresentation:resolved
                                                                         length:strlen(resolved)];
    }
    path = [path stringByDeletingLastPathComponent];
  }
  return path;
}

/* The topmost folder up from folder on the same file system: the disk's top
 * where no mount is known. */
static NSString *TopByDevice(NSString *folder)
{
  unsigned long long device = 0;
  unsigned long long above = 0;
  GWDeviceOfPath(folder, &device);
  while (!GWIsRootFolder(folder)) {
    NSString *parent = [folder stringByDeletingLastPathComponent];
    if (!GWDeviceOfPath(parent, &above) || above != device) {
      break;
    }
    folder = parent;
  }
  return folder;
}

/* The disk folder is on.  By the mounts, not by the device number: two
 * mounts of one file system share the number, and nothing can be renamed
 * from one to the other.  The last of several at one place hides the
 * others. */
static GWTrashDisk *DiskOfFolder(NSString *folder, NSArray *disks)
{
  NSString *real = RealPathOfExisting(folder);
  GWTrashDisk *found = nil;
  for (GWTrashDisk *disk in disks) {
    NSString *top = disk.path;
    NSString *inside = [top hasSuffix:@"/"] ? top : [top stringByAppendingString:@"/"];
    if (([real isEqual:top] || [real hasPrefix:inside]) && [top length] >= [found.path length]) {
      found = disk;
    }
  }
  return found ?: [GWTrashDisk diskAtPath:TopByDevice(real) keepsTrash:YES];
}

static NSArray * (^DiskLister)(void);

@implementation GWTrashSet {
  NSArray * (^_disks)(void);
}

+ (void)setDiskLister:(NSArray * (^)(void))lister
{
  DiskLister = [lister copy];
}

+ (instancetype)defaultSet
{
  static GWTrashSet *set;
  @synchronized(self) {
    if (set == nil) {
      set = [[self alloc] initWithTrash:[GWTrash defaultTrash]
                                  disks:^NSArray * {
                                    return DiskLister != nil ? DiskLister() : @[];
                                  }];
    }
    return set;
  }
}

- (instancetype)initWithTrash:(GWTrash *)home disks:(NSArray * (^)(void))disks
{
  self = [super init];
  if (self != nil) {
    _home = home;
    _disks = [disks copy];
  }
  return self;
}

- (GWTrash *)trashForItemsInFolder:(NSString *)folder
{
  if (_disks == nil) {
    return _home;
  }
  NSArray *disks = _disks();
  GWTrashDisk *disk = DiskOfFolder(folder, disks);
  if ([disk.path isEqual:DiskOfFolder(_home.path, disks).path]) {
    return _home;
  }
  return disk.keepsTrash ? [GWTrash trashOfDisk:disk.path] : nil;
}

- (GWTrash *)trashContainingPath:(NSString *)path
{
  if (path == nil) {
    return nil;
  }
  if ([_home containsPath:path]) {
    return _home;
  }
  if (_disks == nil) {
    return nil;
  }
  /* The path itself says which disk's Trash it can be in: most are in
   * none, and no disk is asked for them. */
  NSArray *parts = [[path stringByStandardizingPath] pathComponents];
  for (NSUInteger i = 1; i + 1 < [parts count]; i++) {
    if (![[parts objectAtIndex:i] isEqual:GWDiskTrashesName]) {
      continue;
    }
    NSString *top = [NSString pathWithComponents:[parts subarrayWithRange:NSMakeRange(0, i)]];
    GWTrash *trash = [GWTrash trashOfDisk:top];
    if ([trash containsPath:path]) {
      return [DiskOfFolder(top, _disks()).path isEqual:RealPathOfExisting(top)] ? trash : nil;
    }
  }
  return nil;
}

- (NSArray *)trashes
{
  NSMutableArray *trashes = [NSMutableArray arrayWithObject:_home];
  NSArray *disks = _disks != nil ? _disks() : @[];
  NSString *own = [disks count] > 0 ? DiskOfFolder(_home.path, disks).path : nil;
  NSMutableSet *seen = [NSMutableSet set];
  for (GWTrashDisk *disk in disks) {
    if (!disk.keepsTrash || [disk.path isEqual:own] || [seen containsObject:disk.path]) {
      continue;
    }
    [seen addObject:disk.path];
    GWTrash *trash = [GWTrash trashOfDisk:disk.path];
    if (trash.exists) {
      [trashes addObject:trash];
    }
  }
  return trashes;
}

- (BOOL)isEmpty
{
  for (GWTrash *trash in [self trashes]) {
    if (![trash isEmpty]) {
      return NO;
    }
  }
  return YES;
}

- (BOOL)looksEmpty
{
  if (![_home isEmpty]) {
    return NO;
  }
  if (_disks == nil) {
    return YES;
  }
  NSString *key = [@"trashempty:" stringByAppendingString:_home.path];
  return [GWAskWithin(key, GWAskLimit, @YES, ^id {
    return @([self isEmpty]);
  }) boolValue];
}

@end
