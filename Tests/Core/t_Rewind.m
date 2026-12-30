/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Rewind without ZFS: snapshot folders faked as plain .zfs/snapshot
 * directories (S-VIEW-341, S-VIEW-350 to S-VIEW-358). */

#import "CoreTestSupport.h"
#import "GWRewind.h"
#import "Testing.h"

static NSString *MakeDir(NSString *root, NSString *relative)
{
  NSString *path = [root stringByAppendingPathComponent:relative];
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return path;
}

static NSString *ReadText(NSString *path)
{
  return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
}

static void WriteText(NSString *path, NSString *text)
{
  [text writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
}

static NSString *Medium(NSDate *date)
{
  NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
  [formatter setDateStyle:NSDateFormatterMediumStyle];
  [formatter setTimeStyle:NSDateFormatterShortStyle];
  return [formatter stringFromDate:date];
}

int main(void)
{
  @autoreleasepool {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *root = MakeTempFolder();
    NSString *dataset = MakeDir(root, @"ds");
    NSString *folder = MakeDir(dataset, @"a/b");
    NSString *snapshots = MakeDir(dataset, @".zfs/snapshot");
    /* Shared by the sets below, which are scopes of their own. */
    NSDate *date = nil;
    GWRewindSnapshot *first = nil;
    NSString *error = nil;

    START_SET("snapshot root")
    PASS_EQUAL(GWRewindSnapshotRoot(folder), dataset, "S-VIEW-350 the nearest .zfs/snapshot above")
    PASS_EQUAL(GWRewindSnapshotRoot(dataset), dataset, "the root itself")
    PASS(GWRewindSnapshotRoot(MakeDir(root, @"plain")) == nil, "none outside a dataset")
    PASS(GWRewindSnapshotRoot(@"a/b") == nil && GWRewindSnapshotRoot(@"") == nil,
         "none for a relative or empty path")
    NSString *inside = MakeDir(snapshots, @"rewind-20261201-120000/a/b");
    PASS(GWRewindSnapshotRoot(inside) == nil, "none inside a snapshot")
    END_SET("snapshot root")

    START_SET("snapshot names")
    date = [GWRewindDateOfSnapshotName(@"rewind-20261201-123456") retain];
    NSDateComponents *parts = [[NSCalendar currentCalendar]
        components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit |
                   NSHourCalendarUnit | NSMinuteCalendarUnit | NSSecondCalendarUnit
          fromDate:date];
    PASS(date != nil && [parts year] == 2026 && [parts month] == 12 && [parts day] == 1 &&
             [parts hour] == 12 && [parts minute] == 34 && [parts second] == 56,
         "S-VIEW-351 a dated name is local time")
    PASS(GWRewindDateOfSnapshotName(@"rewind-20261301-120000") == nil, "month 13 is undated")
    PASS(GWRewindDateOfSnapshotName(@"rewind-20261201-126000") == nil, "minute 60 is undated")
    PASS(GWRewindDateOfSnapshotName(@"rewind-20260230-120000") == nil, "30 February is undated")
    PASS(GWRewindDateOfSnapshotName(@"rewind-20261201-12000") == nil, "a short name is undated")
    PASS(GWRewindDateOfSnapshotName(@"rewind-2026120a-120000") == nil, "a letter is undated")
    END_SET("snapshot names")

    START_SET("snapshots of a folder")
    MakeDir(snapshots, @"rewind-20261202-080000/a/b");
    MakeDir(snapshots, @"manual/a/b");
    MakeDir(snapshots, @"Zed/a/b");
    MakeDir(snapshots, @"rewind-20261130-000000/a");
    NSArray *list = GWRewindSnapshotsOfFolder(folder);
    PASS_EQUAL([list valueForKey:@"name"],
               (@[ @"rewind-20261202-080000", @"rewind-20261201-120000", @"Zed", @"manual" ]),
               "S-VIEW-351 dated newest first, then by character code, only those holding it")
    first = [[list firstObject] retain];
    PASS_EQUAL(first.folderPath,
               [snapshots stringByAppendingPathComponent:@"rewind-20261202-080000/a/b"],
               "a snapshot's copy of the folder")
    PASS_EQUAL([first title], Medium(first.date), "S-VIEW-354 dated in the user's locale")
    PASS_EQUAL([[list lastObject] title], @"manual", "undated by its name")
    PASS([GWRewindSnapshotsOfFolder(MakeDir(root, @"plain2")) count] == 0, "none outside a dataset")

    WriteFile(first.folderPath, @"b.txt", 1);
    WriteFile(first.folderPath, @"A.txt", 1);
    WriteFile(first.folderPath, @".hidden", 1);
    MakeDir(first.folderPath, @"c");
    PASS_EQUAL(GWRewindItemNames(first.folderPath), (@[ @"A.txt", @"b.txt", @"c" ]),
               "S-VIEW-354 items without dot names, case ignored")
    END_SET("snapshots of a folder")

    START_SET("restore")
    PASS_EQUAL(GWRewindRestorePath(@"x.txt", folder),
               [folder stringByAppendingPathComponent:@"x.txt"],
               "S-VIEW-341 its own name while free")
    WriteFile(folder, @"x.txt", 1);
    PASS_EQUAL([GWRewindRestorePath(@"x.txt", folder) lastPathComponent], @"x (restored).txt",
               "then (restored) before the extension")
    WriteFile(folder, @"x (restored).txt", 1);
    PASS_EQUAL([GWRewindRestorePath(@"x.txt", folder) lastPathComponent], @"x (restored 2).txt",
               "then numbered")
    [files createSymbolicLinkAtPath:[folder stringByAppendingPathComponent:@"Makefile"]
                withDestinationPath:@"/nonexistent/target"
                              error:NULL];
    PASS_EQUAL([GWRewindRestorePath(@"Makefile", folder) lastPathComponent], @"Makefile (restored)",
               "a dangling link takes the name; no extension, none added")

    MakeDir(first.folderPath, @"c/d");
    WriteFile([first.folderPath stringByAppendingPathComponent:@"c/d"], @"e", 5);
    NSString *made = GWRewindRestoreItem(@"c", first.folderPath, folder, &error);
    PASS_EQUAL(made, [folder stringByAppendingPathComponent:@"c"],
               "S-VIEW-358 a folder is restored")
    PASS([files fileExistsAtPath:[made stringByAppendingPathComponent:@"d/e"]], "with its contents")
    WriteFile(first.folderPath, @"x.txt", 3);
    made = GWRewindRestoreItem(@"x.txt", first.folderPath, folder, &error);
    PASS_EQUAL([made lastPathComponent], @"x (restored 2).txt", "never over an existing item")
    PASS([[files attributesOfItemAtPath:[folder stringByAppendingPathComponent:@"x.txt"]
                                  error:NULL] fileSize] == 1,
         "the existing item is untouched")
    made = GWRewindRestoreItem(@"gone", first.folderPath, folder, &error);
    PASS(made == nil && [error isEqualToString:@"gone is not in the snapshot."],
         "an item no longer there fails by name")
    END_SET("restore")

    START_SET("schedule")
    NSString *home = MakeDir(root, @"home");
    NSString *job = [root stringByAppendingPathComponent:@"rewind"];
    WriteText(job, @"#!/bin/sh\n");
    PASS(!GWRewindHasSchedule(home, job), "the job must be executable")
    [files setAttributes:@{NSFilePosixPermissions : @0755} ofItemAtPath:job error:NULL];
    PASS(!GWRewindHasSchedule(home, job), "and home a dataset")
    MakeDir(home, @".zfs/snapshot");
    PASS(GWRewindHasSchedule(home, job), "S-VIEW-352 then it is available")
    PASS(!GWRewindHasSchedule(folder, job), "a folder below a dataset is not a home of its own")
    END_SET("schedule")

    START_SET("activity")
    GWRewindActivity *activity = [[GWRewindActivity alloc] init];
    PASS(!activity.busy, "idle at first")
    [activity listingStarted];
    PASS(activity.busy && [activity.status isEqual:@"Looking for snapshots..."], "listing")
    [activity restoreStarted];
    [activity listingEndedWithCount:4];
    PASS(activity.busy && [activity.status isEqual:@"Restoring..."],
         "S-VIEW-356 a listing that ends leaves a running restore's text")
    PASS(activity.restoring && !activity.listing, "S-VIEW-355 a restore is known to run")
    [activity restoreEndedWithCount:1];
    PASS(!activity.busy && [activity.status isEqual:@"1 item restored."], "one item, singular")
    [activity listingStarted];
    [activity restoreStarted];
    [activity restoreEndedWithCount:2];
    PASS(activity.busy && [activity.status isEqual:@"Looking for snapshots..."],
         "a restore that ends gives the line back to the listing")
    [activity listingEndedWithCount:0];
    PASS_EQUAL(activity.status, @"No snapshot has this folder in it yet.", "no snapshot")
    [activity listingStarted];
    [activity listingEndedWithCount:3];
    PASS_EQUAL(activity.status, @"", "snapshots found, nothing to say")
    [activity restoreStarted];
    [activity restoreEndedWithCount:2];
    PASS_EQUAL(activity.status, @"2 items restored.", "items, plural")
    END_SET("activity")

    RemoveFolder(root);
    [first release];
    [date release];
  }
  return 0;
}
