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
  [watch start:^(GWUnopenedDisk *disk) {
    [told addObject:[NSString stringWithFormat:@"%@|%@|%d", disk.disk, disk.name,
                                               disk.reason == GWPoolReasonForeign]];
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
                                                   "echo 'foreign da0p1 my tank'\n"
                                                   "echo 'damaged da1p1 '\n"
                                                   "echo 'unmounted da3p1 by the user'\n"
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
    NSSet *both = [NSSet setWithObjects:@"da0p1|my tank|1", @"da1p1||0", nil];
    PASS([[NSSet setWithArray:told] isEqual:both],
         "each disk that was not opened is told of, with its name or without, and why");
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
    [watch start:^(GWUnopenedDisk *disk) {
      [told addObject:disk];
    }];
    [told removeAllObjects];
    [watch takeLine:@"foreign da0p1 tank"];
    PASS([told count] == 0, "not at once");
    [watch takeLine:@"mounted da0p1"];
    Spin(0.6);
    PASS([told count] == 0, "not when it is mounted after all");
    [watch takeLine:@"foreign da0p1 tank"];
    Spin(0.6);
    PASS([told count] == 0, "nor when a restarted daemon names it after the user unmounted it");
    [watch takeLine:@"gone da0p1"];
    [watch takeLine:@"foreign da0p1 tank"];
    [watch takeLine:@"gone da0p1"];
    Spin(0.6);
    PASS([told count] == 0, "nor when it is pulled out before");
    [watch takeLine:@"foreign da0p1 tank"];
    [watch takeLine:@"foreign da0p1 tank"];
    Spin(0.6);
    [watch takeLine:@"foreign da0p1 tank"];
    Spin(0.6);
    PASS([told count] == 1, "once while it is connected");
    PASS([[told lastObject] waiting], "it can be opened or ejected as long as it is connected");
    [watch takeLine:@"gone da0p1"];
    [watch takeLine:@"foreign da0p1 tank"];
    Spin(0.6);
    PASS([told count] == 2, "and again when it is connected again");
    PASS(![[told objectAtIndex:0] waiting] && [[told lastObject] waiting],
         "an answer to the first time is not taken for the disk that is there now");
    [watch takeLine:@"mounted da0p1"];
    PASS(![[told lastObject] waiting], "nor one about a disk that was opened meanwhile");
    [told removeLastObject];
    [watch takeLine:@"unmounted da7p1 tank"];
    Spin(0.6);
    PASS([told count] == 1, "a disk that is only not mounted is not told of");
    [watch takeLine:@"damaged da7p1 tank"];
    Spin(0.6);
    PASS([told count] == 2 && [[told lastObject] reason] == GWPoolReasonDamaged,
         "until the system tried to open it, as after the login");
    [watch takeLine:@""];
    [watch takeLine:@"unmounted"];
    [watch takeLine:@"foreign"];
    [watch takeLine:@"something da5 else"];
    [watch takeLine:@"foreign da6p1 tank"];
    [watch stop];
    Spin(0.6);
    PASS([told count] == 2, "no other line, and nothing after the end, tells of one");
    END_SET("when a disk is told of")

    GWUnopenedDisk *foreign =
        [[[GWUnopenedDisk alloc] initWithDisk:@"da0p1" name:@"my tank"
                                       reason:GWPoolReasonForeign] autorelease];
    GWUnopenedDisk *damaged =
        [[[GWUnopenedDisk alloc] initWithDisk:@"da0p1" name:@"my tank"
                                       reason:GWPoolReasonDamaged] autorelease];
    GWUnopenedDisk *nameless[] = {
      [[[GWUnopenedDisk alloc] initWithDisk:@"da0p1"
                                       name:@""
                                     reason:GWPoolReasonForeign] autorelease],
      [[[GWUnopenedDisk alloc] initWithDisk:@"da0p1" name:nil
                                     reason:GWPoolReasonDamaged] autorelease]
    };

    START_SET("the words")
    PASS([[foreign alertTitle] isEqual:@"The disk \"my tank\" was used with another computer."] &&
             [[foreign alertText] isEqual:@"Open it read-only, or Eject it."],
         "a disk from another computer");
    PASS([[damaged alertTitle] isEqual:@"The disk \"my tank\" could not be read."] &&
             [[damaged alertText] hasPrefix:@"Eject it, then plug it in again. If this keeps"],
         "a damaged one");
    PASS([[nameless[0] alertTitle] rangeOfString:@"\""].location == NSNotFound &&
             [[nameless[1] alertTitle] rangeOfString:@"\""].location == NSNotFound &&
             ![[nameless[0] alertTitle] isEqual:[nameless[1] alertTitle]],
         "the title names the disk only if it has a name");
    PASS([[foreign alertText] rangeOfString:@"ZFS"].location == NSNotFound &&
             [[foreign alertText] rangeOfString:@"pool"].location == NSNotFound &&
             [[damaged alertText] rangeOfString:@"pool"].location == NSNotFound,
         "without the words of the file system");
    END_SET("the words")

    START_SET("the choices")
    PASS([[foreign alertChoices:NO]
             isEqual:(@[ @(GWPoolChoiceOpenReadOnly), @(GWPoolChoiceEject) ])] &&
             [[foreign alertChoices:YES]
                 isEqual:(@[
                   @(GWPoolChoiceOpenReadOnly), @(GWPoolChoiceEject), @(GWPoolChoiceIgnore)
                 ])],
         "a disk from another computer is opened or ejected, or left when more on it is in use");
    for (int others = 0; others < 2; others++) {
      PASS([[damaged alertChoices:others]
               isEqual:(@[ @(GWPoolChoiceEject), @(GWPoolChoiceIgnore) ])],
           "a damaged one is never forced open");
    }
    [foreign turnOutDamaged];
    PASS([[foreign alertTitle] isEqual:[damaged alertTitle]] &&
             [[foreign alertChoices:YES] isEqual:[damaged alertChoices:YES]],
         "one that could not be opened read-only is asked about as damaged");
    PASS([GWPoolChoiceTitle(GWPoolChoiceOpenReadOnly) isEqual:@"Open Read-Only"] &&
             [GWPoolChoiceTitle(GWPoolChoiceEject) isEqual:@"Eject"] &&
             [GWPoolChoiceTitle(GWPoolChoiceIgnore) isEqual:@"Ignore"],
         "the buttons");
    END_SET("the choices")

    [manager removeItemAtPath:top error:NULL];
  }
  return 0;
}

#endif
