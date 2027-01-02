/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#ifndef GW_DISK_ARBITRATION_H
#define GW_DISK_ARBITRATION_H

/* The exit statuses of gw-diskarb (S-PLAT-606). */
enum { StatusDone = 0, StatusFailed = 1, StatusUsage = 2, StatusNotManaged = 3, StatusBusy = 4 };

/* Asks the daemon to "unmount" or "eject" the volume or disk that target, a
 * mount point or a device, names, or prints the name of its "disk", and
 * answers one of the statuses. */
int GWDiskRequest(const char *command, const char *target, int force);

/* Prints the disk events until the standard input ends; returns only when
 * that cannot be done.  arguments start this program again. */
int GWDiskWatch(char **arguments);

#endif
