/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPaths.h"

BOOL GWIsRootFolder(NSString *path)
{
  /* No path at all is asked about too, and nil equals nothing. */
  return path == nil || [[path stringByDeletingLastPathComponent] isEqualToString:path];
}
