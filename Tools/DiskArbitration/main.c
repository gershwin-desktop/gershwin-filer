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
 *   gw-diskarb open-readonly <device>
 *   gw-diskarb disk <mount point>
 *   gw-diskarb watch
 *   gw-diskarb pools
 *
 * A program of its own, because the daemon's client library brings the
 * system's CoreFoundation and libdispatch, which must not share a process
 * with GNUstep's.  Filer and Disk Utility run it.
 *
 * open-readonly mounts a ZFS pool for reading only, also one that was last
 * used on another computer and not ejected there, which the daemon never
 * does by itself.  Nothing is written to it.  It is for a user who has asked
 * for just that.
 *
 * The exit status of unmount, eject and open-readonly:
 *   0  done
 *   1  refused or failed, with the reason on the error output
 *   2  wrong arguments
 *   3  not a volume or disk that the daemon manages, so the caller unmounts
 *      it as it does any other
 *   4  in use
 *
 * disk prints the name of the disk or partition ("da0s1") that holds the
 * volume mounted there, also where the mount itself names no device, and
 * exits with 3 where there is none.  It is ended by SIGALRM when the daemon
 * does not answer within DiskAnswerLimit seconds.
 *
 * watch prints one line for each event ("appeared da0s1", "disappeared da0",
 * "changed da0s1"), the disks already there first, until the end of its
 * standard input: a caller that dies takes it along.
 *
 * pools does the same for disks that hold a ZFS pool only:
 *   mounted da0p1      it is mounted
 *   foreign da0p1 N    it was not mounted because it was last used on
 *                      another computer; N is the pool's name, nothing when
 *                      it has none
 *   damaged da0p1 N    it could not be mounted for any other reason
 *   unmounted da0p1 N  it appeared and is not mounted, and no mount failed:
 *                      it waits for the login, or the user unmounted it
 *   gone da0p1         a disk, with a pool or not, is gone
 * A pool that is unmounted later says nothing. */

#include "GWDiskArbitration.h"

#include <stdio.h>
#include <string.h>
#include <unistd.h>

enum { DiskAnswerLimit = 3 };

int main(int argc, char **argv)
{
  const char *command = argc > 1 ? argv[1] : "";

  if (argc == 2 && (strcmp(command, "watch") == 0 || strcmp(command, "pools") == 0)) {
    return GWDiskWatch(argv);
  }
  if (argc == 3 && (strcmp(command, "unmount") == 0 || strcmp(command, "eject") == 0 ||
                    strcmp(command, "open-readonly") == 0 || strcmp(command, "disk") == 0)) {
    if (strcmp(command, "disk") == 0) {
      alarm(DiskAnswerLimit);
    }
    return GWDiskRequest(command, argv[2], 0);
  }
  if (argc == 4 && strcmp(command, "unmount") == 0 && strcmp(argv[2], "-f") == 0) {
    return GWDiskRequest(command, argv[3], 1);
  }
  fprintf(stderr, "usage: gw-diskarb unmount [-f] <mount point or device>\n"
                  "       gw-diskarb eject <mount point or device>\n"
                  "       gw-diskarb open-readonly <device>\n"
                  "       gw-diskarb disk <mount point>\n"
                  "       gw-diskarb watch\n"
                  "       gw-diskarb pools\n");
  return StatusUsage;
}
