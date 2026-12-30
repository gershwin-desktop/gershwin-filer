/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import <Foundation/Foundation.h>

/* Whether no folder is above path: "/", on Windows the root of a drive
 * ("C:/"), the empty path and nil.  What climbs from a folder to the root ends
 * here; the root is its own parent, so a climb that looks for "/" alone
 * never ends on Windows. */
extern BOOL GWIsRootFolder(NSString *path);
