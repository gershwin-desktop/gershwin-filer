/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* (S-PLAT-618) Which programs keep a disk busy: what the system's tool
 * printed, the names the user knows, the sentence, and one real lookup. */

#import "GWVolumeUsers.h"
#import "Testing.h"
#import <GWCoreServices/GWTaskLaunch.h>
#include <unistd.h>

int main(void)
{
  @autoreleasepool {
    START_SET("what the tools print")
    NSArray *pids = @[ @12, @345 ];
    PASS_EQUAL(GWVolumeUsersInOutput(GWSystemLinux,
                                     @"find: '/proc/9/fd': Permission denied\n"
                                     @"/proc/345/fd/3\n/proc/12/cwd\n/proc/12/fd/4\n"),
               pids, "Linux: each process once, no error line")
    NSString *fstat = @"USER     CMD          PID   FD MOUNT      INUM MODE         SZ|DV R/W\n"
                      @"ada      zsh           12   wd /media/USB    2 drwxr-xr-x     512  r\n"
                      @"ada      Player 2     345    7 /media/USB    9 -rw-r--r--    4096  r\n"
                      @"ada      Player 2     345 text /media/USB    8 -rwxr-xr-x    4096  r\n";
    PASS_EQUAL(GWVolumeUsersInOutput(GWSystemFreeBSD, fstat), pids,
               "BSD: a command with a space and a number in it")
    PASS_EQUAL(GWVolumeUsersInOutput(GWSystemOpenBSD, @"ada bash 12 3* /m 2 -rw- r 1\n"), @[ @12 ],
               "a descriptor marked with a star")
    PASS([GWVolumeUsersInOutput(GWSystemLinux, nil) count] == 0, "nothing printed, nobody named")
    PASS(
        [GWVolumeUsersArguments(GWSystemLinux, @"/media/a[1]*") containsObject:@"/media/a\\[1]\\*"],
        "a name is searched for as it is, not as a pattern")
    END_SET("what the tools print")

    START_SET("names")
    PASS_EQUAL(GWProgramTitle(@"/System/Applications/TextEdit.app/TextEdit", @"TextEdit", nil),
               @"TextEdit", "an application by its name")
    PASS_EQUAL(
        GWProgramTitle(@"/usr/bin/bash", @"bash", @"/System/Applications/Terminal.app/Terminal"),
        @"Terminal (bash)", "a shell with the application it runs in")
    PASS_EQUAL(GWProgramTitle(@"/usr/bin/mpv", @"mpv", nil), @"mpv", "a plain program")
    PASS_EQUAL(GWProgramTitle(nil, @"smbd", nil), @"smbd", "one whose file is not told")
    PASS(GWProgramTitle(nil, nil, nil) == nil, "one that is gone has no name")
    END_SET("names")

    START_SET("the sentence")
    PASS([GWVolumeBusyText(@[ @"A", @"B" ], @[ @"x.iso" ], @[]) rangeOfString:@"A, B"].location !=
             NSNotFound,
         "programs come first")
    PASS([GWVolumeBusyText(@[], @[ @"x.iso" ], @[]) rangeOfString:@"\"x.iso\""].location !=
             NSNotFound,
         "then an image attached from the disk")
    PASS([GWVolumeBusyText(@[], @[], @[ @"DATA" ]) rangeOfString:@"\"DATA\""].location !=
             NSNotFound,
         "then a disk mounted inside it")
    END_SET("the sentence")

    START_SET("a real lookup")
    NSString *tool = [@"/usr/bin"
        stringByAppendingPathComponent:GWVolumeUsersTool(GWCurrentSystem()) ?: @"none"];
    if (GWCurrentSystem() != GWSystemLinux ||
        ![[NSFileManager defaultManager] isExecutableFileAtPath:tool]) {
      SKIP("needs a mount of its own, or the links of /proc")
    }
    char made[] = "/tmp/gwusers-[1]*-XXXXXX";
    NSString *folder = [NSString stringWithUTF8String:mkdtemp(made)];
    NSTask *sleeper = [[[NSTask alloc] init] autorelease];
    [sleeper setLaunchPath:@"/bin/sleep"];
    [sleeper setArguments:@[ @"30" ]];
    [sleeper setCurrentDirectoryPath:folder];
    [sleeper launch];
    /* The child changes its folder after the call returned. */
    NSArray *found = @[];
    for (int i = 0; i < 50 && [found count] == 0; i++) {
      [NSThread sleepForTimeInterval:0.05];
      NSTask *find = [[[NSTask alloc] init] autorelease];
      NSPipe *pipe = [NSPipe pipe];
      [find setLaunchPath:tool];
      [find setArguments:GWVolumeUsersArguments(GWCurrentSystem(), folder)];
      [find setStandardOutput:pipe];
      [find setStandardError:pipe];
      [find launch];
      NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
      [find waitUntilExit];
      NSString *output = [[[NSString alloc] initWithData:data
                                                encoding:NSUTF8StringEncoding] autorelease];
      found = GWVolumeUsersInOutput(GWCurrentSystem(), output);
    }
    PASS_EQUAL(found, @[ @([sleeper processIdentifier]) ],
               "a program whose working folder is there is found, and no other")
    PASS([[GWProgramTitles(found) firstObject] length] > 0, "and has a name")
    [sleeper terminate];
    [sleeper waitUntilExit];
    rmdir([folder fileSystemRepresentation]);
    END_SET("a real lookup")
  }
  return 0;
}
