/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Disks with a pool that the system did not open (S-PLAT-620), told by a
 * script in the place of gw-diskarb. */

#import "GWPoolWatch.h"
#import "Testing.h"
#import <AppKit/NSApplication.h>

#if defined(_WIN32)

int main(void)
{
  return 0;
}

#else

static NSMutableArray *told;

@interface GWPoolWatch (Lines)
- (void)takeLine:(NSString *)line;
@end

static void Spin(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

/* Waits for a file the script makes, at most ten seconds. */
static BOOL Appears(NSString *path)
{
  for (int i = 0; i < 100 && ![[NSFileManager defaultManager] fileExistsAtPath:path]; i++) {
    Spin(0.1);
  }
  return [[NSFileManager defaultManager] fileExistsAtPath:path];
}

static GWPoolWatch *Watch(NSString *tool)
{
  GWPoolWatch *watch = [[[GWPoolWatch alloc] initWithTool:tool] autorelease];
  [watch setSettleTime:0.2];
  [watch start:^(NSString *disk, NSString *name) {
    [told addObject:[NSString stringWithFormat:@"%@|%@", disk, name]];
  }];
  return watch;
}

int main(void)
{
  @autoreleasepool {
    NSFileManager *manager = [NSFileManager defaultManager];
    NSString *top = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    NSString *tool = [top stringByAppendingPathComponent:@"gw-diskarb"];
    NSString *ran = [top stringByAppendingPathComponent:@"ran"];
    NSString *ended = [top stringByAppendingPathComponent:@"ended"];
    NSString *script = [NSString stringWithFormat:@"#!/bin/sh\n"
                                                   "echo \"$*\" >'%@'\n"
                                                   "echo 'unmounted da0p1 my tank'\n"
                                                   "echo 'unmounted da1p1 '\n"
                                                   "echo 'mounted da2p1'\n"
                                                   "cat >/dev/null\n"
                                                   "echo done >'%@'\n",
                                                  ran, ended];
    GWPoolWatch *watch;

    told = [[NSMutableArray alloc] init];
    [manager createDirectoryAtPath:top withIntermediateDirectories:YES attributes:nil error:NULL];
    [script writeToFile:tool atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    [manager setAttributes:@{NSFilePosixPermissions : @0700} ofItemAtPath:tool error:NULL];

    START_SET("where the tool runs")
    {
      __block int asked = 0;
      NSString * (^locator)(NSString *) = ^NSString *(NSString *name) {
        asked++;
        return [name isEqual:@"gw-diskarb"] ? tool : nil;
      };
      PASS(GWPoolWatchTool([top stringByAppendingPathComponent:@"none"], locator) == nil &&
               asked == 0,
           "not on a system that mounts no pools");
      PASS([GWPoolWatchTool(top, locator) isEqual:tool], "on one that does");
      PASS(GWPoolWatchTool(top,
                           ^NSString *(NSString *name) {
                             return nil;
                           }) == nil,
           "but not without gw-diskarb");
      Watch(nil);
      Spin(0.5);
      PASS([told count] == 0 && ![manager fileExistsAtPath:ran], "without it nothing runs");
    }
    END_SET("where the tool runs")

    START_SET("the tool's lines")
    watch = Watch(tool);
    for (int i = 0; i < 100 && [told count] < 2; i++) {
      Spin(0.1);
    }
    NSSet *both = [NSSet setWithObjects:@"da0p1|my tank", @"da1p1|", nil];
    PASS([[NSSet setWithArray:told] isEqual:both],
         "each disk that was not opened is told of, with its name or without");
    PASS([[NSString stringWithContentsOfFile:ran encoding:NSUTF8StringEncoding
                                       error:NULL] isEqual:@"pools\n"],
         "the tool is asked for pools");
    PASS(![manager fileExistsAtPath:ended], "it runs as long as the watch");
    [watch stop];
    PASS(Appears(ended), "and ends with it");
    END_SET("the tool's lines")

    START_SET("when a disk is told of")
    watch = [[[GWPoolWatch alloc] initWithTool:@"/nonexistent/gw-diskarb"] autorelease];
    [watch setSettleTime:0.3];
    [watch start:^(NSString *disk, NSString *name) {
      [told addObject:disk];
    }];
    [told removeAllObjects];
    [watch takeLine:@"unmounted da0p1 tank"];
    PASS([told count] == 0, "not at once");
    [watch takeLine:@"mounted da0p1"];
    Spin(0.6);
    PASS([told count] == 0, "not when it is mounted after all");
    [watch takeLine:@"unmounted da0p1 tank"];
    Spin(0.6);
    PASS([told count] == 0, "nor when a restarted daemon names it after the user unmounted it");
    [watch takeLine:@"gone da0p1"];
    [watch takeLine:@"unmounted da0p1 tank"];
    [watch takeLine:@"gone da0p1"];
    Spin(0.6);
    PASS([told count] == 0, "nor when it is pulled out before");
    [watch takeLine:@"unmounted da0p1 tank"];
    [watch takeLine:@"unmounted da0p1 tank"];
    Spin(0.6);
    [watch takeLine:@"unmounted da0p1 tank"];
    Spin(0.6);
    PASS([told count] == 1, "once while it is connected");
    [watch takeLine:@"gone da0p1"];
    [watch takeLine:@"unmounted da0p1 tank"];
    Spin(0.6);
    PASS([told count] == 2, "and again when it is connected again");
    [watch takeLine:@""];
    [watch takeLine:@"unmounted"];
    [watch takeLine:@"something da5 else"];
    [watch takeLine:@"unmounted da6p1 tank"];
    [watch stop];
    Spin(0.6);
    PASS([told count] == 2, "no other line, and nothing after the end, tells of one");
    END_SET("when a disk is told of")

    START_SET("the words")
    PASS([GWUnopenedPoolTitle(@"my tank") rangeOfString:@"my tank"].location != NSNotFound &&
             [GWUnopenedPoolTitle(@"") rangeOfString:@"\"\""].location == NSNotFound,
         "the title names the disk if it has a name");
    PASS([GWUnopenedPoolText() length] > 0, "the text says what may be the matter");
    END_SET("the words")

    [manager removeItemAtPath:top error:NULL];
  }
  return 0;
}

#endif
