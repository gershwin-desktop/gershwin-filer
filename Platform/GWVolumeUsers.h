/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which programs keep a disk busy (S-PLAT-618).  The system's own tool
 * lists them: find(1) over the links in /proc on Linux, fstat(1) on the
 * BSDs.  Reading what a tool printed and wording it are plain functions;
 * GWVolumes runs the tool. */

#ifndef GW_VOLUME_USERS_H
#define GW_VOLUME_USERS_H

#import "GWVolumes.h"
#import <Foundation/Foundation.h>

/* The name of the tool that lists the users of a mount point, nil where
 * the system has none, and its arguments. */
NSString *GWVolumeUsersTool(GWSystem system);
NSArray *GWVolumeUsersArguments(GWSystem system, NSString *mountPoint);
/* The process numbers in what it printed, each once, in ascending order. */
NSArray *GWVolumeUsersInOutput(GWSystem system, NSString *output);

/* What the user calls the program: the application when executable lies in
 * one, or "Terminal (bash)" for a program run inside one; owner is the
 * executable of the application it was started from, nil when there is
 * none.  nil when nothing is known. */
NSString *GWProgramTitle(NSString *executable, NSString *processName, NSString *owner);
/* The programs of pids by their titles, each once, in order of name. */
NSArray *GWProgramTitles(NSArray *pids);

/* The sentence of the alert that names programs; images are the names of
 * attached disk images whose files lie on the disk, inside the names of
 * volumes mounted below it. */
NSString *GWVolumeBusyText(NSArray *programs, NSArray *images, NSArray *inside);

#endif
