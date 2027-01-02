/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Unmounts, ejects, names and watches disks through NextBSD's disk arbitration
 * daemon (S-PLAT-615), which mounts removable media for the user at the
 * console and lets that user unmount and eject them without root.
 *
 *   gw-diskarb unmount [-f] <mount point or device>
 *   gw-diskarb eject <mount point or device>
 *   gw-diskarb disk <mount point>
 *   gw-diskarb watch
 *
 * A program of its own, because the daemon's client library brings the
 * system's CoreFoundation and libdispatch, which must not share a process
 * with GNUstep's.  Filer and Disk Utility run it.
 *
 * The exit status of unmount and eject:
 *   0  done
 *   1  refused or failed, with the reason on the error output
 *   2  wrong arguments
 *   3  not a volume or disk that the daemon manages, so the caller unmounts
 *      it as it does any other
 *   4  in use
 *
 * disk prints the name of the disk or partition ("da0s1") that holds the
 * volume mounted there, also where the mount itself names no device, and
 * exits with 3 where there is none.
 *
 * watch prints one line for each event ("appeared da0s1", "disappeared da0",
 * "changed da0s1"), the disks already there first, until the end of its
 * standard input: a caller that dies takes it along. */

#include "GWDiskArbitration.h"

#include <stdio.h>
#include <string.h>

int main(int argc, char **argv)
{
  const char *command = argc > 1 ? argv[1] : "";

  if (argc == 2 && strcmp(command, "watch") == 0) {
    return GWDiskWatch(argv);
  }
  if (argc == 3 && (strcmp(command, "unmount") == 0 || strcmp(command, "eject") == 0 ||
                    strcmp(command, "disk") == 0)) {
    return GWDiskRequest(command, argv[2], 0);
  }
  if (argc == 4 && strcmp(command, "unmount") == 0 && strcmp(argv[2], "-f") == 0) {
    return GWDiskRequest(command, argv[3], 1);
  }
  fprintf(stderr, "usage: gw-diskarb unmount [-f] <mount point or device>\n"
                  "       gw-diskarb eject <mount point or device>\n"
                  "       gw-diskarb disk <mount point>\n"
                  "       gw-diskarb watch\n");
  return StatusUsage;
}
