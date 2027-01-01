/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2027 Simon Peter
 */

#import "GWBundledTool.h"

NSString *GWBundledTool(NSString *name)
{
  if (![@[ @"sshfs", @"archivemount" ] containsObject:name]) {
    return nil;
  }
  for (NSString *folder in NSSearchPathForDirectoriesInDomains(GSToolsDirectory,
                                                               NSSystemDomainMask, YES)) {
    NSString *path = [folder stringByAppendingPathComponent:name];
    if ([[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
      return path;
    }
  }
  return nil;
}
