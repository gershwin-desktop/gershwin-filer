/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#include "GWDiskArbitration.h"

#include <CoreFoundation/CoreFoundation.h>
#include <DiskArbitration/DiskArbitration.h>
#include <dispatch/dispatch.h>

#include <sys/event.h>
#include <sys/sysctl.h>
#include <sys/types.h>
#include <sys/user.h>

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static const char *const DaemonName = "diskarbitrationd";

static int poolsOnly;

static void printEvent(const char *event, DADiskRef disk)
{
  if (poolsOnly) {
    GWDiskPrintPool(event, disk);
    return;
  }
  const char *name = DADiskGetBSDName(disk);

  /* A volume without a device (a network one) has no name. */
  if (name != NULL) {
    printf("%s %s\n", event, name);
    fflush(stdout);
  }
}

static void diskAppeared(DADiskRef disk, void *context)
{
  (void)context;
  printEvent("appeared", disk);
}

static void diskDisappeared(DADiskRef disk, void *context)
{
  (void)context;
  printEvent("disappeared", disk);
}

static void diskChanged(DADiskRef disk, CFArrayRef keys, void *context)
{
  (void)keys;
  (void)context;
  printEvent("changed", disk);
}

/* The daemon's process, 0 when it is not found. */
static pid_t daemonProcess(void)
{
  int name[] = { CTL_KERN, KERN_PROC, KERN_PROC_PROC };
  struct kinfo_proc *processes = NULL;
  size_t size = 0, i;
  pid_t found = 0;

  if (sysctl(name, 3, NULL, &size, NULL, 0) != 0) {
    return 0;
  }
  /* Room for processes that start in between. */
  size += size / 4;
  processes = malloc(size);
  if (processes != NULL && sysctl(name, 3, processes, &size, NULL, 0) == 0) {
    for (i = 0; i < size / sizeof(*processes) && found == 0; i++) {
      if (strcmp(processes[i].ki_comm, DaemonName) == 0) {
        found = processes[i].ki_pid;
      }
    }
  }
  free(processes);
  return found;
}

/* Sleeps until the end of the standard input, which ends the program, and
 * answers its exit status.  A daemon that was started again knows nothing of
 * the session of before, and no event would ever come: this program starts
 * itself again when the daemon ends.  Its new session waits for the next
 * daemon, which names all disks. */
static int waitForEnd(int queue, char **arguments)
{
  struct kevent event;
  char ignored[64];

  for (;;) {
    int count = kevent(queue, NULL, 0, &event, 1, NULL);
    if (count < 0 && errno == EINTR) {
      continue;
    }
    if (count <= 0) {
      return StatusFailed;
    }
    if (event.filter == EVFILT_PROC) {
      execvp(arguments[0], arguments);
      return StatusFailed;
    }
    if (read(STDIN_FILENO, ignored, sizeof(ignored)) <= 0) {
      return StatusDone;
    }
  }
}

int GWDiskWatch(char **arguments)
{
  struct kevent change;
  int queue;
  pid_t daemon;
  /* This session only makes sure that the daemon runs: the one that is used
   * comes after its end is watched, so no end is missed in between. */
  DASessionRef session = DASessionCreate(NULL);

  if (session == NULL) {
    fprintf(stderr, "gw-diskarb: the disk arbitration daemon does not answer\n");
    return StatusFailed;
  }
  CFRelease(session);
  poolsOnly = strcmp(arguments[1], "pools") == 0;
  queue = kqueue();
  EV_SET(&change, STDIN_FILENO, EVFILT_READ, EV_ADD, 0, 0, NULL);
  if (queue < 0 || kevent(queue, &change, 1, NULL, 0, NULL) != 0) {
    fprintf(stderr, "gw-diskarb: the standard input cannot be watched: %s\n", strerror(errno));
    return StatusFailed;
  }
  daemon = daemonProcess();
  EV_SET(&change, (uintptr_t)daemon, EVFILT_PROC, EV_ADD | EV_ONESHOT, NOTE_EXIT, 0, NULL);
  if (daemon == 0 || kevent(queue, &change, 1, NULL, 0, NULL) != 0) {
    /* A system may hide the processes of others.  The disks are watched all
     * the same, until the daemon ends. */
    fprintf(stderr, "gw-diskarb: a restart of the daemon will not be noticed\n");
  }
  session = DASessionCreate(NULL);
  if (session == NULL) {
    fprintf(stderr, "gw-diskarb: the disks cannot be watched\n");
    return StatusFailed;
  }
  /* The events come on a queue while this thread sleeps.  Not on a run loop:
   * NextBSD's never sleeps, and kept a processor busy all session long. */
  DASessionSetDispatchQueue(session, dispatch_queue_create("gw-diskarb.events", NULL));
  DARegisterDiskAppearedCallback(session, NULL, diskAppeared, NULL);
  DARegisterDiskDisappearedCallback(session, NULL, diskDisappeared, NULL);
  DARegisterDiskDescriptionChangedCallback(session, NULL, NULL, diskChanged, NULL);
  /* The session stays until the program ends, which an event may be printed
   * at just now: no exit handler runs. */
  _exit(waitForEnd(queue, arguments));
}
