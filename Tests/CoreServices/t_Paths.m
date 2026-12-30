/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPaths.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  @autoreleasepool {
    START_SET("the root folder")
    PASS(GWIsRootFolder(@"/"), "/ is the root")
    PASS(GWIsRootFolder(@""), "nothing is above the empty path")
    PASS(GWIsRootFolder(nil), "nor above no path at all, so a climb from there ends at once")
    PASS(!GWIsRootFolder(@"/usr"), "a folder in the root is not the root")
    PASS(!GWIsRootFolder(@"/usr/"), "nor is it with a slash at its end")
    PASS(!GWIsRootFolder(@"/usr/lib"), "nor is a folder further down")
    NSString *path = NSHomeDirectory();
    int steps = 0;
    while (!GWIsRootFolder(path) && steps < 1000) {
      path = [path stringByDeletingLastPathComponent];
      steps++;
    }
    PASS(steps < 1000 && [path length] > 0, "a climb from the home folder ends at a root")
    END_SET("the root folder")
  }
  return 0;
}
