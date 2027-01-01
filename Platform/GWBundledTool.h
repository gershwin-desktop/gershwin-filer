/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2027 Simon Peter
 */

#import <Foundation/Foundation.h>

/* The path of a program the build brings along (sshfs, archivemount), which
 * comes before the operating system's; nil for any other name, and where it
 * was not built.  Only those names: the System domain also holds tools named
 * like system commands, which must not stand in for them. */
NSString *GWBundledTool(NSString *name);
