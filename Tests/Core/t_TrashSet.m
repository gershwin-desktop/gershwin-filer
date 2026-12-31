/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* One Trash made of the home folder's and one per disk (S-OPS-410 to
 * S-OPS-413).  The disks are folders the set is told are mounts. */

#import "GWDSStore.h"
#import "GWTrashSet.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#include <unistd.h>

static ino_t Inode(NSString *path)
{
  struct stat st;
  return lstat([path fileSystemRepresentation], &st) == 0 ? st.st_ino : 0;
}

static mode_t Mode(NSString *path)
{
  struct stat st;
  return lstat([path fileSystemRepresentation], &st) == 0 ? (st.st_mode & 07777) : 0;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  NSString *home = P(root, @"home");
  NSString *stick = P(root, @"stick");
  NSString *share = P(root, @"share");
  NSString *own = [NSString stringWithFormat:@".Trashes/%lu", (unsigned long)getuid()];
  for (NSString *name in @[ @"home", @"stick", @"share" ]) {
    MakeFolder(root, name);
  }
  MakeFolder(stick, @"docs");
  NSMutableArray *disks = [NSMutableArray array];
  [disks addObject:[GWTrashDisk diskAtPath:@"/" keepsTrash:YES]];
  [disks addObject:[GWTrashDisk diskAtPath:home keepsTrash:YES]];
  [disks addObject:[GWTrashDisk diskAtPath:stick keepsTrash:YES]];
  [disks addObject:[GWTrashDisk diskAtPath:share keepsTrash:NO]];
  GWTrash *homeTrash = [[[GWTrash alloc] initWithPath:P(home, @".Trash")] autorelease];
  GWTrashSet *set = [[[GWTrashSet alloc] initWithTrash:homeTrash
                                                 disks:^NSArray * {
                                                   return [[disks copy] autorelease];
                                                 }] autorelease];
  GWOperationQueue *queue = [[[GWOperationQueue alloc] initWithTrashSet:set] autorelease];
  queue.protectedPaths = @[];
  queue.postsDistributedNotifications = NO;
  queue.defaults = [[[NSUserDefaults alloc] init] autorelease];
  ScriptedDelegate *d = [[ScriptedDelegate new] autorelease];
  NSString *stickTrash = P(stick, own);
  GWOperation *op = nil;
  NSError *error = nil;

  START_SET("an item is thrown away on its own disk")
  PASS([[set trashes] count] == 1 && [set isEmpty], "a disk nothing was thrown away on has none")
  WriteText(P(P(stick, @"docs"), @"a.txt"), @"a");
  WriteText(P(home, @"a.txt"), @"home");
  ino_t before = Inode(P(P(stick, @"docs"), @"a.txt"));
  op = Run(queue, GWOperationKindTrash, P(stick, @"docs"), nil, @[ @"a.txt" ], d);
  PASS(op.state == GWOperationStateDone && Inode(P(stickTrash, @"a.txt")) == before,
       "it is renamed into the disk's own Trash, not copied")
  PASS(!Exists(P(homeTrash.path, @"a.txt")), "the home folder's Trash gets nothing of it")
  PASS(Mode(P(stick, @".Trashes")) == 01333 && Mode(stickTrash) == 0700,
       "every user can add a Trash, and each is private")
  GWDSStore *store = [GWDSStore storeAtPath:P(stickTrash, @".DS_Store")];
  PASS([[store stringForName:@"a.txt" code:@"ptbL"] isEqual:@"docs/"] &&
           [[store stringForName:@"a.txt" code:@"ptbN"] isEqual:@"a.txt"],
       "its origin is kept there, from the top of the disk")
  op = Run(queue, GWOperationKindTrash, home, nil, @[ @"a.txt" ], d);
  PASS(Exists(P(homeTrash.path, @"a.txt")), "an item of the home folder's disk goes to that Trash")
  PASS([[[set trashes] valueForKey:@"path"] isEqual:(@[ homeTrash.path, stickTrash ])] &&
           ![set isEmpty],
       "both are the Trash")
  PASS([[set trashContainingPath:P(stickTrash, @"a.txt")].path isEqual:stickTrash] &&
           [set trashContainingPath:P(homeTrash.path, @"a.txt")] == homeTrash &&
           [set trashContainingPath:P(stick, @"docs")] == nil,
       "a path tells which Trash it is in")
  END_SET("an item is thrown away on its own disk")

  START_SET("put back, undo and empty on a disk")
  /* The next computer mounts the disk elsewhere. */
  NSString *moved = P(root, @"elsewhere");
  rename([stick fileSystemRepresentation], [moved fileSystemRepresentation]);
  [disks addObject:[GWTrashDisk diskAtPath:moved keepsTrash:YES]];
  op = Run(queue, GWOperationKindPutBack, P(moved, own), nil, @[ @"a.txt" ], d);
  PASS(op.state == GWOperationStateDone && Exists(P(P(moved, @"docs"), @"a.txt")),
       "an item goes back where it came from, wherever the disk is mounted now")
  [disks removeLastObject];
  rename([moved fileSystemRepresentation], [stick fileSystemRepresentation]);
  op = Run(queue, GWOperationKindTrash, P(stick, @"docs"), nil, @[ @"a.txt" ], d);
  SpinUntilDone([queue undoWithDelegate:d error:&error], 15);
  PASS(Exists(P(P(stick, @"docs"), @"a.txt")), "undo takes it out of the disk's Trash")
  op = Run(queue, GWOperationKindTrash, P(stick, @"docs"), nil, @[ @"a.txt" ], d);
  GWTrash *onStick = [GWTrash trashOfDisk:stick];
  op = Run(queue, GWOperationKindEmptyTrash, onStick.path, onStick.path, [onStick visibleNames], d);
  PASS([onStick isEmpty] && Exists(P(homeTrash.path, @"a.txt")),
       "emptying one disk's Trash leaves the others alone")
  WriteText(P(stickTrash, @"x"), @"x");
  GWOperationRequest *renaming = [GWOperationRequest requestWithKind:GWOperationKindRename
                                                              source:stickTrash
                                                         destination:stickTrash
                                                               names:@[ @"x" ]];
  renaming.targetNames = @[ @"y" ];
  PASS([queue addRequest:renaming delegate:d error:&error] == nil &&
           [error code] == GWOperationErrorInTrash,
       "nothing is renamed in it")
  END_SET("put back, undo and empty on a disk")

  START_SET("S-OPS-413 a disk that goes takes its Trash along")
  WriteText(P(stick, @"b.txt"), @"b");
  op = Run(queue, GWOperationKindTrash, stick, nil, @[ @"b.txt" ], d);
  GWTrashDisk *gone = [disks objectAtIndex:2];
  [gone retain];
  [disks removeObject:gone];
  PASS([[set trashes] count] == 1, "it is no longer part of the Trash")
  [disks addObject:gone];
  PASS([[set trashes] count] == 2 && Exists(P(stickTrash, @"b.txt")),
       "and is again when it returns")
  [gone release];
  END_SET("S-OPS-413 a disk that goes takes its Trash along")

  START_SET("S-OPS-412 a disk without a Trash")
  WriteText(P(share, @"s.txt"), @"s");
  error = nil;
  op = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindTrash
                                                      source:share
                                                 destination:nil
                                                       names:@[ @"s.txt" ]]
                delegate:d
                   error:&error];
  PASS(op == nil && [error code] == GWOperationErrorNoTrash && Exists(P(share, @"s.txt")) &&
           ![queue canTrashItemsInFolder:share],
       "nothing is copied from a share: the request is refused")
  op = Run(queue, GWOperationKindCopy, home, share, @[ @".Trash" ], d);
  PASS(Exists(P(share, @".Trash")), "a copy arrives there")
  NSUInteger asked = d.confirmCount;
  d.confirmAnswer = YES;
  SpinUntilDone([queue undoWithDelegate:d error:&error], 15);
  PASS(!Exists(P(share, @".Trash")) && d.confirmCount == asked + 1,
       "undoing it deletes the copy, after the question a delete asks")

  NSString *blocked = P(root, @"blocked");
  MakeFolder(root, @"blocked");
  symlink([home fileSystemRepresentation], [P(blocked, @".Trashes") fileSystemRepresentation]);
  PASS([GWTrash trashOfDisk:blocked].standing == GWTrashUnusable &&
           ![[GWTrash trashOfDisk:blocked] ensureExists:NULL],
       "a link in place of the folder is not followed")
  END_SET("S-OPS-412 a disk without a Trash")

  START_SET("an origin never leads off its disk")
  GWDSStore *store = [GWDSStore storeAtPath:P(stickTrash, @".DS_Store")];
  NSArray *folders = @[ @"../home/", @"out/", @"docs/" ];
  symlink([home fileSystemRepresentation], [P(stick, @"out") fileSystemRepresentation]);
  for (NSUInteger i = 0; i < [folders count]; i++) {
    NSString *name = [NSString stringWithFormat:@"o%lu", (unsigned long)i];
    WriteText(P(stickTrash, name), @"o");
    [store setString:name forName:name code:@"ptbN"];
    [store setString:[folders objectAtIndex:i] forName:name code:@"ptbL"];
  }
  [store setString:@"../home/o3" forName:@"o3" code:@"ptbN"];
  [store setString:@"docs/" forName:@"o3" code:@"ptbL"];
  [store writeToPath:P(stickTrash, @".DS_Store")];
  GWTrash *trash = [GWTrash trashOfDisk:stick];
  PASS([trash originalPathForName:@"o0"] == nil, "not by its folder")
  PASS([trash originalPathForName:@"o1"] == nil, "not through a link on the disk")
  PASS([trash originalPathForName:@"o3"] == nil, "not by its name")
  PASS([[trash originalPathForName:@"o2"] isEqual:P(P(stick, @"docs"), @"o2")],
       "one on the disk is taken")
  END_SET("an origin never leads off its disk")

  RemoveFolder(root);
  [pool release];
  return 0;
}
