/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#ifndef GW_DISK_ARBITRATION_H
#define GW_DISK_ARBITRATION_H

#include <DiskArbitration/DiskArbitration.h>

/* The exit statuses of gw-diskarb (S-PLAT-606). */
enum { StatusDone = 0, StatusFailed = 1, StatusUsage = 2, StatusNotManaged = 3, StatusBusy = 4 };

/* Asks the daemon to "unmount" or "eject" the volume or disk that target, a
 * mount point or a device, names, or to open the pool on it with
 * "open-readonly", or prints the name of its "disk", and answers one of the
 * statuses. */
int GWDiskRequest(const char *command, const char *target, int force);

/* Whether the daemon found a pool on disk. */
int GWDiskHoldsPool(DADiskRef disk);

/* Prints the line of "pools" for a disk that did event ("appeared",
 * "changed" or "disappeared"), or nothing when it holds no pool. */
void GWDiskPrintPool(const char *event, DADiskRef disk);

/* Prints the disk events ("watch") or those of pools ("pools"), as the first
 * of arguments says, until the standard input ends, and ends the program then;
 * returns only when that cannot be done.  arguments start this program again. */
int GWDiskWatch(char **arguments);

#endif
