/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DiskTrash.m - an item is thrown away on its own disk, and the Trash
 * window shows the Trash of every disk as one (S-OPS-410 to S-OPS-413).
 * The other disk is the memory file system, which every account may write
 * to; where there is none, or it is the home folder's own, the test cannot
 * run. */

#import "ItemsSupport.h"
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const Memory = @"/dev/shm";

static BOOL IsOtherDisk(void)
{
  struct stat home, other;
  return stat([NSHomeDirectory() fileSystemRepresentation], &home) == 0 &&
         stat([Memory fileSystemRepresentation], &other) == 0 && home.st_dev != other.st_dev &&
         access([Memory fileSystemRepresentation], W_OK | X_OK) == 0;
}

static unsigned long long Inode(NSString *path)
{
  struct stat st;
  return lstat([path fileSystemRepresentation], &st) == 0 ? (unsigned long long)st.st_ino : 0;
}

static void Menu(WTPClient *client, NSString *path)
{
  /* A command that raises a question answers late. */
  [[(NSDistantObject *)client.app connectionForProxy] setReplyTimeout:4.0];
  NS_DURING
  [client.app performMenuItem:path];
  NS_HANDLER
  NS_ENDHANDLER
  [[(NSDistantObject *)client.app connectionForProxy] setReplyTimeout:60.0];
}

static void MoveToTrash(WTPClient *client, NSString *name, NSNumber *window)
{
  [client.app selectItems:[NSArray arrayWithObject:name] inWindow:window];
  [client waitUntilIdle:20.0];
  Menu(client, @"File > Move to Trash");
  [client waitUntilIdle:20.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("Items: one Trash on each disk")
  WTPClient *client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  if (!IsOtherDisk()) {
    SKIP("there is no second disk this account may write to")
  }
  [client waitUntilIdle:20.0];
  NSString *root = [Memory
      stringByAppendingPathComponent:[NSString stringWithFormat:@"disktrash-%d", (int)getpid()]];
  [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  NSString *name = [NSString stringWithFormat:@"both-%d.txt", (int)getpid()];
  NSString *item = [root stringByAppendingPathComponent:name];
  NSString *homeTrash = [NSHomeDirectory() stringByAppendingPathComponent:@".Trash"];
  NSString *diskTrash =
      [Memory stringByAppendingPathComponent:[NSString stringWithFormat:@".Trashes/%lu",
                                                                        (unsigned long)getuid()]];
  NSString *atHome = [homeTrash stringByAppendingPathComponent:name];
  NSString *onDisk = [diskTrash stringByAppendingPathComponent:name];
  ItemsWrite(item, @"disk");
  unsigned long long before = Inode(item);
  NSNumber *window = ItemsOpen(client, root);
  MoveToTrash(client, name, window);
  PASS(ITEMS_WAIT(Inode(onDisk) == before, 5.0),
       "S-OPS-410 the item is renamed into the Trash of its own disk")
  PASS(![fm fileExistsAtPath:atHome] && ![fm fileExistsAtPath:item], "and copied nowhere")

  /* An item of the same name on the home folder's disk. */
  NSString *homeRoot = [NSHomeDirectory() stringByAppendingPathComponent:[root lastPathComponent]];
  [fm createDirectoryAtPath:homeRoot withIntermediateDirectories:YES attributes:nil error:NULL];
  ItemsWrite([homeRoot stringByAppendingPathComponent:name], @"home");
  NSNumber *homeWindow = ItemsOpen(client, homeRoot);
  MoveToTrash(client, name, homeWindow);
  PASS(ITEMS_WAIT([fm fileExistsAtPath:atHome], 5.0),
       "an item of the home folder's disk goes to the home folder's Trash")
  ItemsClose(client, homeWindow);

  NSNumber *trash = ItemsOpen(client, homeTrash);
  NSCountedSet *shown = nil;
  PASS(ITEMS_WAIT((shown = [NSCountedSet setWithArray:ItemsNames(client, trash)],
                   [shown countForObject:name] == 2),
                  5.0),
       "S-OPS-413 the Trash window shows both (%s)", WTPStr(ItemsNames(client, trash)))

  Menu(client, @"Filer > Empty Trash...");
  NSNumber *modal = ItemsModalPanel(client, 5.0);
  PASS(modal != nil, "Empty Trash asks")
  /* The panel is listed a moment before its buttons are in it. */
  PASS(
      ITEMS_WAIT([WTPClient succeeded:[client.app pressButton:@"Empty Trash" inWindow:modal]], 5.0),
      "the question has its button")
  PASS(ITEMS_WAIT(![fm fileExistsAtPath:atHome] && ![fm fileExistsAtPath:onDisk], 10.0),
       "S-OPS-413 once, and erases the items of both disks")
  PASS(ItemsModalPanel(client, 1.0) == nil, "nothing more is asked")
  [client waitUntilIdle:20.0];
  PASS(ITEMS_WAIT([ItemsNames(client, trash) count] == 0, 5.0), "the window is empty")
  ItemsClose(client, trash);
  ItemsClose(client, window);
  [fm removeItemAtPath:root error:NULL];
  [fm removeItemAtPath:homeRoot error:NULL];
  END_SET("Items: one Trash on each disk")

  [pool release];
  return 0;
}
