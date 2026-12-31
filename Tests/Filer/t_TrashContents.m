/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-OPS-413: the Trash window shows the items of every disk's Trash, also
 * where they share a name, and those of a disk only while it is there. */

#import "GWSidebar.h"
#import "GWTrashContents.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#include <unistd.h>

NSString *const GWSidebarVolumesDidChangeNotification = @"GWSidebarVolumesDidChange";

static NSString *P(NSString *folder, NSString *name)
{
  return [folder stringByAppendingPathComponent:name];
}

static void Write(NSString *path)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [@"x" writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
}

static BOOL Await(BOOL (^met)(void))
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:10];
  while (!met() && [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  return met();
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwtrash%d", getpid()]]
      stringByResolvingSymlinksInPath];
  NSString *stick = P(root, @"stick");
  NSString *home = P(root, @"home/.Trash");
  NSString *other = P(stick, [NSString stringWithFormat:@".Trashes/%lu", (unsigned long)getuid()]);
  Write(P(home, @"a.txt"));
  Write(P(home, @"c.txt"));
  Write(P(other, @"a.txt"));
  Write(P(other, @"b.txt"));
  NSMutableArray *disks =
      [NSMutableArray arrayWithObjects:[GWTrashDisk diskAtPath:@"/" keepsTrash:YES], nil];
  GWTrash *homeTrash = [[[GWTrash alloc] initWithPath:home] autorelease];
  GWTrashSet *set = [[[GWTrashSet alloc] initWithTrash:homeTrash
                                                 disks:^NSArray * {
                                                   return [[disks copy] autorelease];
                                                 }] autorelease];
  __block NSUInteger changes = 0;
  GWFolderModel *model = [GWFolderModel modelForPath:home];
  GWTrashContents *contents = [[GWTrashContents alloc] initWithTrashSet:set
                                                                changed:^{
                                                                  changes++;
                                                                }];
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];

  START_SET("S-OPS-413 the items of every disk")
  PASS([contents itemsWithModel:model] == model.items, "one disk: the folder's own items")
  [disks addObject:[GWTrashDisk diskAtPath:stick keepsTrash:YES]];
  [center postNotificationName:GWSidebarVolumesDidChangeNotification object:nil];
  NSArray *all = @[ @"a.txt", @"a.txt", @"b.txt", @"c.txt" ];
  PASS(Await(^BOOL {
         return [[[contents itemsWithModel:model] valueForKey:@"name"] isEqual:all];
       }) &&
           changes > 0,
       "a disk that comes adds its items, in the order of the folder")
  NSArray *items = [contents itemsWithModel:model];
  PASS([contents itemsWithModel:model] == items, "the same array while nothing changes")
  PASS([[NSSet setWithArray:[items valueForKey:@"placeKey"]] count] == 4 &&
           [[NSSet setWithArray:[items valueForKey:@"path"]] count] == 4,
       "items of one name have places and paths of their own")
  Write(P(other, @"d.txt"));
  PASS(Await(^BOOL {
         return [[contents itemsWithModel:model] count] == 5;
       }),
       "a change on the other disk shows")
  [disks removeLastObject];
  [center postNotificationName:GWSidebarVolumesDidChangeNotification object:nil];
  PASS(Await(^BOOL {
         return [contents itemsWithModel:model] == model.items;
       }),
       "a disk that goes takes its items along")
  END_SET("S-OPS-413 the items of every disk")

  [contents close];
  [contents release];
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
