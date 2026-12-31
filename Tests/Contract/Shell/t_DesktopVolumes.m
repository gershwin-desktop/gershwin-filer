/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DesktopVolumes.m - which mounted volumes the desktop shows and how they
 * look, judged by the pixels on the screen (S-DESK-016, S-DESK-050):
 * - a share wears the same hard disk as the System Disk, never the globe;
 * - a share whose mount point lies under a dot folder is not shown;
 * - two shares of one name each have an icon of their own (S-DESK-055).
 * The shares are served over sftp by the local sftp server through sshfs
 * (FUSE), so no network, account or root is needed; without sshfs the test
 * is skipped. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

static NSString *SftpServer(void)
{
  NSArray *places = [NSArray arrayWithObjects: @"/usr/lib/openssh/sftp-server",
                             @"/usr/libexec/sftp-server", @"/usr/lib/ssh/sftp-server",
                             @"/usr/libexec/openssh/sftp-server", nil];
  NSUInteger i;

  for (i = 0; i < [places count]; i++)
    {
      if ([[NSFileManager defaultManager] isExecutableFileAtPath: [places objectAtIndex: i]])
        {
          return [places objectAtIndex: i];
        }
    }
  return nil;
}

/* The desktop item showing path, nil when there is none. */
static NSDictionary *ItemAt(WTPClient *c, NSNumber *desktop, NSString *path)
{
  NSArray *items = ShItems(c, desktop);
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      if ([[[items objectAtIndex: i] objectForKey: WTPItemPath] isEqual: path])
        {
          return [items objectAtIndex: i];
        }
    }
  return nil;
}

/* Waits up to timeout seconds for the desktop to show path. */
static NSDictionary *AwaitItem(WTPClient *c, NSNumber *desktop, NSString *path,
                               NSTimeInterval timeout)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSDictionary *item = nil;

  while (item == nil && [until timeIntervalSinceNow] > 0)
    {
      [c waitUntilIdle: 5.0];
      item = ItemAt(c, desktop, path);
      if (item == nil)
        {
          [NSThread sleepForTimeInterval: 0.3];
        }
    }
  return item;
}

/* Grabs the screen's rect (y up) into file. */
static void Grab(NSRect rect, NSString *file)
{
  NSInteger height = [[[ShSh(@"xdotool getdisplaygeometry", NULL)
      componentsSeparatedByString: @" "] lastObject] integerValue];

  ShSh([NSString stringWithFormat: @"DISPLAY=%@ import -window root -crop %dx%d+%d+%d +repage '%@'",
                                   ShDisplay(), (int)NSWidth(rect), (int)NSHeight(rect),
                                   (int)NSMinX(rect), (int)(height - NSMaxY(rect)), file], NULL);
}

/* The share of the pixels of two pictures that differ more than a little. */
static double Difference(NSString *a, NSString *b)
{
  NSString *out = ShSh([NSString stringWithFormat:
      @"compare -metric AE -fuzz 12%% '%@' '%@' null: 2>&1; echo; identify -format '%%w %%h' '%@'",
      a, b, a], NULL);
  NSArray *lines = [out componentsSeparatedByString: @"\n"];
  NSArray *size = [[lines lastObject] componentsSeparatedByString: @" "];
  double area;

  if ([lines count] < 2 || [size count] != 2)
    {
      return 1.0;
    }
  area = [[size objectAtIndex: 0] doubleValue] * [[size objectAtIndex: 1] doubleValue];
  return area > 0 ? [[lines objectAtIndex: 0] doubleValue] / area : 1.0;
}

/* Mounts the folder back at mnt through sshfs; YES when it is mounted. */
static BOOL Mount(NSString *ssh, NSString *back, NSString *mnt)
{
  int status = -1;

  ShSh([NSString stringWithFormat: @"mkdir -p '%@' '%@' && echo s > '%@/seed.txt'", back, mnt,
                                   back], NULL);
  ShSh([NSString stringWithFormat: @"sshfs -o ssh_command=%@ x:%@ '%@'", ssh, back, mnt], &status);
  return status == 0;
}

static void Unmount(NSString *mnt)
{
  ShSh([NSString stringWithFormat: @"fusermount -u '%@' || fusermount -uz '%@'", mnt, mnt], NULL);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *home = ShHome();
  NSString *server = SftpServer();
  NSString *ssh = [home stringByAppendingPathComponent: @"wtp-dv-ssh.sh"];
  NSString *back = [home stringByAppendingPathComponent: @"wtp-dv-server"];
  WTPClient *client = [WTPClient connectWithTimeout: 5.0];
  NSNumber *dn = nil;
  BOOL fuse = NO;
  int status = -1;

  if (client != nil)
    {
      [client waitUntilIdle: 20.0];
      dn = [[ShWindowsOfKind(client, WTPKindDesktop) lastObject] objectForKey: WTPWindowNumber];
    }
  ShSh(@"command -v sshfs && command -v fusermount", &status);
  if (server != nil && [fm fileExistsAtPath: @"/dev/fuse"] && status == 0)
    {
      /* The local sftp server stands in for a remote one. */
      ShWrite(ssh, [NSString stringWithFormat: @"#!/bin/sh\nexec %@\n", server]);
      [fm setAttributes: [NSDictionary dictionaryWithObject: [NSNumber numberWithShort: 0755]
                                                     forKey: NSFilePosixPermissions]
           ofItemAtPath: ssh
                  error: NULL];
      fuse = YES;
    }

  START_SET("S-DESK-050 a share wears the hard disk")
    NSString *mnt = [home stringByAppendingPathComponent:
                              [NSString stringWithFormat: @"wtp-dv-share-%d", (int)getpid()]];
    NSString *mine = [NSTemporaryDirectory() stringByAppendingPathComponent: @"wtp-dv-share.png"];
    NSString *disk = [NSTemporaryDirectory() stringByAppendingPathComponent: @"wtp-dv-root.png"];
    NSDictionary *item, *root;
    NSRect shareIcon, rootIcon;
    double difference;

    if (client == nil || dn == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (!fuse)
      {
        SKIP("no sshfs, fusermount or sftp server here")
      }
    if (!Mount(ssh, back, mnt))
      {
        ShSh([NSString stringWithFormat: @"rmdir '%@'", mnt], NULL);
        SKIP("sshfs cannot mount here")
      }
    item = AwaitItem(client, dn, mnt, 15.0);
    root = ShItemNamed(client, dn, @"System Disk");
    /* The old application leaves a share outside the volume folders off
     * the desktop. */
    WTP_RULE_HOLDS(item != nil && root != nil, "S-DESK-016",
                   "the share is on the desktop beside the System Disk");
    if (item == nil || root == nil)
      {
        Unmount(mnt);
        ShSh([NSString stringWithFormat: @"rmdir '%@'", mnt], NULL);
        SKIP("the share is not on the desktop, so its picture cannot be judged")
      }
    shareIcon = NSRectFromString([item objectForKey: WTPItemIconFrame]);
    rootIcon = NSRectFromString([root objectForKey: WTPItemIconFrame]);
    PASS(NSEqualSizes(shareIcon.size, rootIcon.size) && NSWidth(rootIcon) > 0,
         "its icon is as large as the System Disk's (%s, %s)",
         WTPStr(NSStringFromRect(shareIcon)), WTPStr(NSStringFromRect(rootIcon)))
    Grab(shareIcon, mine);
    Grab(rootIcon, disk);
    difference = Difference(mine, disk);
    WTP_RULE_HOLDS(difference < 0.05, "S-DESK-050",
                   "a mounted share wears the hard disk of the System Disk, not the globe "
                   "(%.0f%% of the pixels differ)", difference * 100.0);
    Unmount(mnt);
    ShSh([NSString stringWithFormat: @"rmdir '%@'", mnt], NULL);
    [fm removeItemAtPath: mine error: NULL];
    [fm removeItemAtPath: disk error: NULL];
  END_SET("S-DESK-050 a share wears the hard disk")

  START_SET("S-DESK-016 a share under a dot folder is not shown")
    NSString *shown = [home stringByAppendingPathComponent:
                                [NSString stringWithFormat: @"wtp-dv-shown-%d", (int)getpid()]];
    NSString *dot = [home stringByAppendingPathComponent:
                              [NSString stringWithFormat: @".wtp-dv-%d", (int)getpid()]];
    NSString *hidden = [dot stringByAppendingPathComponent: @"Share"];

    if (client == nil || dn == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (!fuse)
      {
        SKIP("no sshfs, fusermount or sftp server here")
      }
    /* The hidden share first: once the other one is shown, the desktop has
     * read the table with both in it. */
    if (!Mount(ssh, back, hidden) || !Mount(ssh, back, shown))
      {
        Unmount(hidden);
        ShSh([NSString stringWithFormat: @"rmdir '%@' '%@' '%@'", shown, hidden, dot], NULL);
        SKIP("sshfs cannot mount here")
      }
    if (AwaitItem(client, dn, shown, 15.0) == nil)
      {
        Unmount(shown);
        Unmount(hidden);
        ShSh([NSString stringWithFormat: @"rmdir '%@' '%@' '%@'", shown, hidden, dot], NULL);
        SKIP("the application shows no share outside the volume folders")
      }
    [NSThread sleepForTimeInterval: 1.0];
    [client waitUntilIdle: 10.0];
    PASS(ItemAt(client, dn, hidden) == nil,
         "a share mounted under a dot folder is not on the desktop (%s)",
         WTPStr([[ShItems(client, dn) valueForKey: WTPItemPath] description]))
    Unmount(shown);
    Unmount(hidden);
    ShSh([NSString stringWithFormat: @"rmdir '%@' '%@' '%@'", shown, hidden, dot], NULL);
  END_SET("S-DESK-016 a share under a dot folder is not shown")

  START_SET("S-DESK-055 two disks of one name")
    NSString *top = [home stringByAppendingPathComponent:
                              [NSString stringWithFormat: @"wtp-dv-same-%d", (int)getpid()]];
    NSString *one = [top stringByAppendingPathComponent: @"a/USB"];
    NSString *two = [top stringByAppendingPathComponent: @"b/USB"];
    NSString *cleanUp = [NSString stringWithFormat:
        @"rmdir '%@' '%@' '%@/a' '%@/b' '%@'", one, two, top, top, top];
    NSDictionary *first, *second;

    if (client == nil || dn == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (!fuse)
      {
        SKIP("no sshfs, fusermount or sftp server here")
      }
    if (!Mount(ssh, back, one) || !Mount(ssh, back, two))
      {
        Unmount(one);
        ShSh(cleanUp, NULL);
        SKIP("sshfs cannot mount here")
      }
    AwaitItem(client, dn, one, 15.0);
    second = AwaitItem(client, dn, two, 15.0);
    first = ItemAt(client, dn, one);
    WTP_RULE_HOLDS(first != nil && second != nil, "S-DESK-055", "both are on the desktop");
    WTP_RULE_HOLDS(first != nil && second != nil
                     && !NSIntersectsRect(NSRectFromString([first objectForKey: WTPItemIconFrame]),
                                          NSRectFromString([second objectForKey: WTPItemIconFrame])),
                   "S-DESK-055", "side by side, not one over the other (%s, %s)",
                   WTPStr([first objectForKey: WTPItemIconFrame]),
                   WTPStr([second objectForKey: WTPItemIconFrame]));
    Unmount(one);
    Unmount(two);
    ShSh(cleanUp, NULL);
  END_SET("S-DESK-055 two disks of one name")

  [fm removeItemAtPath: back error: NULL];
  [fm removeItemAtPath: ssh error: NULL];
  [pool release];
  return 0;
}
