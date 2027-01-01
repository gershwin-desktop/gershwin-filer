/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWInspectorSummary.h"

NSImage *GWSummaryPicture(NSArray *paths)
{
  /* Several items wear the theme's stack of documents, as in the old
   * application; the toolkit has no picture of its own for many files. */
  if ([paths count] > 1) {
    return [NSImage imageNamed:NSImageNameMultipleDocuments];
  }
  return [[NSWorkspace sharedWorkspace] iconForFile:[paths firstObject]];
}
