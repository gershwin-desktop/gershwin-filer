/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPaths.h"

BOOL GWIsRootFolder(NSString *path)
{
  return [[path stringByDeletingLastPathComponent] isEqualToString:path];
}
