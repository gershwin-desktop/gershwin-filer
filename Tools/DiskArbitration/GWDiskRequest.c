/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#include "GWDiskArbitration.h"

#include <CoreFoundation/CoreFoundation.h>
#include <DiskArbitration/DiskArbitration.h>
#include <dispatch/dispatch.h>

#include <errno.h>
#include <limits.h>
#include <mach/error.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *const DevicePrefix = "/dev/";

/* How the daemon passes on the error number of a failed system call: as a
 * kernel error of the Unix subsystem, 3.  No installed header names it. */
static DAReturn unixError(int number)
{
  return (DAReturn)(err_kern | err_sub(3) | number);
}

#pragma mark - Finding the disk

/* The disk whose volume is mounted at path, NULL when none is.  The library
 * answers any other path with the volume the path lies on, which would be
 * the startup disk for a mount point that has just gone. */
static DADiskRef copyDiskMountedAt(DASessionRef session, const char *path)
{
  char wanted[PATH_MAX], found[PATH_MAX];
  CFURLRef url;
  DADiskRef disk;
  CFDictionaryRef description = NULL;
  CFURLRef mounted;
  int matches = 0;

  if (realpath(path, wanted) == NULL) {
    return NULL;
  }
  url = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)wanted,
                                                (CFIndex)strlen(wanted), TRUE);
  if (url == NULL) {
    return NULL;
  }
  disk = DADiskCreateFromVolumePath(NULL, session, url);
  CFRelease(url);
  if (disk == NULL) {
    return NULL;
  }
  description = DADiskCopyDescription(disk);
  if (description != NULL) {
    mounted = CFDictionaryGetValue(description, kDADiskDescriptionVolumePathKey);
    matches = mounted != NULL &&
              CFURLGetFileSystemRepresentation(mounted, TRUE, (UInt8 *)found, sizeof(found)) &&
              strcmp(found, wanted) == 0;
    CFRelease(description);
  }
  if (!matches) {
    CFRelease(disk);
    return NULL;
  }
  return disk;
}

/* The disk target names, NULL when the daemon does not know it. */
static DADiskRef copyDisk(DASessionRef session, const char *target)
{
  size_t prefix = strlen(DevicePrefix);
  DADiskRef disk;
  CFDictionaryRef description;

  if (target[0] == '/' && strncmp(target, DevicePrefix, prefix) != 0) {
    return copyDiskMountedAt(session, target);
  }
  disk = DADiskCreateFromBSDName(NULL, session, target[0] == '/' ? target + prefix : target);
  if (disk == NULL) {
    return NULL;
  }
  /* A disk is made for any name; only one the daemon knows is described. */
  description = DADiskCopyDescription(disk);
  if (description == NULL) {
    CFRelease(disk);
    return NULL;
  }
  CFRelease(description);
  return disk;
}

#pragma mark - Unmount, eject and open

/* The exit status for what the daemon answered, its reason printed. */
static int statusOfAnswer(const char *command, const char *target, DADissenterRef dissenter)
{
  DAReturn answer;
  CFStringRef reason;
  char text[256] = "";

  if (dissenter == NULL) {
    return StatusDone;
  }
  answer = DADissenterGetStatus(dissenter);
  if (answer == kDAReturnSuccess) {
    return StatusDone;
  }
  /* A disk whose volumes the daemon cannot mount is not one of its own. */
  if (answer == kDAReturnUnsupported && strcmp(command, "unmount") == 0) {
    return StatusNotManaged;
  }
  reason = DADissenterGetStatusString(dissenter);
  if (reason == NULL || !CFStringGetCString(reason, text, sizeof(text), kCFStringEncodingUTF8) ||
      text[0] == '\0') {
    /* A failed system call comes as its error number in the Unix system. */
    if (answer == unixError((int)err_get_code(answer))) {
      snprintf(text, sizeof(text), "%s", strerror((int)err_get_code(answer)));
    }
    else if (answer == kDAReturnBusy) {
      snprintf(text, sizeof(text), "%s", strerror(EBUSY));
    }
    else if (answer == kDAReturnNotMounted) {
      snprintf(text, sizeof(text), "not mounted");
    }
    else if (answer == kDAReturnNotPermitted || answer == kDAReturnNotPrivileged) {
      snprintf(text, sizeof(text), "%s", strerror(EPERM));
    }
    else {
      snprintf(text, sizeof(text), "the disk arbitration daemon answered 0x%x", (unsigned)answer);
    }
  }
  fprintf(stderr, "gw-diskarb: %s %s: %s\n", command, target, text);
  return answer == kDAReturnBusy || answer == unixError(EBUSY) ? StatusBusy : StatusFailed;
}

typedef struct {
  const char *command;
  const char *target;
  int status;
  dispatch_semaphore_t answered;
} Request;

static void requestAnswered(DADiskRef disk, DADissenterRef dissenter, void *context)
{
  Request *request = context;

  (void)disk;
  request->status = statusOfAnswer(request->command, request->target, dissenter);
  dispatch_semaphore_signal(request->answered);
}

int GWDiskRequest(const char *command, const char *target, int force)
{
  Request request = { command, target, StatusFailed, NULL };
  dispatch_queue_t queue;
  /* No session: the daemon does not run, so it manages nothing. */
  DASessionRef session = DASessionCreate(NULL);
  DADiskRef disk = session != NULL ? copyDisk(session, target) : NULL;

  if (disk == NULL) {
    if (session != NULL) {
      CFRelease(session);
    }
    return StatusNotManaged;
  }
  if (strcmp(command, "disk") == 0) {
    /* A mount that is a disk of its own is named by its path. */
    const char *name = DADiskGetBSDName(disk);
    int status = name != NULL && name[0] != '/' ? StatusDone : StatusNotManaged;

    if (status == StatusDone) {
      printf("%s\n", name);
    }
    CFRelease(disk);
    CFRelease(session);
    return status;
  }
  if (strcmp(command, "open-readonly") == 0 && !GWDiskHoldsPool(disk)) {
    CFRelease(disk);
    CFRelease(session);
    return StatusNotManaged;
  }
  /* Not on a run loop: NextBSD's never sleeps while it waits, and keeps a
   * processor busy until the answer comes. */
  queue = dispatch_queue_create("gw-diskarb.request", NULL);
  request.answered = dispatch_semaphore_create(0);
  DASessionSetDispatchQueue(session, queue);
  if (strcmp(command, "open-readonly") == 0) {
    /* Always both: the daemon overrides another computer's claim to a pool
     * only for a mount that writes nothing. */
    CFStringRef arguments[] = { CFSTR("force"), CFSTR("ro"), NULL };
    DADiskMountWithArguments(disk, NULL, kDADiskMountOptionDefault, requestAnswered, &request,
                             arguments);
  }
  else if (strcmp(command, "eject") == 0) {
    /* Only a whole disk is ejected; the daemon unmounts its volumes first
     * and does not eject it when one of them is in use. */
    DADiskRef whole = DADiskCopyWholeDisk(disk);
    CFRelease(disk);
    disk = whole;
    if (disk == NULL) {
      DASessionSetDispatchQueue(session, NULL);
      dispatch_release(queue);
      dispatch_release(request.answered);
      CFRelease(session);
      return StatusNotManaged;
    }
    DADiskEject(disk, kDADiskEjectOptionDefault, requestAnswered, &request);
  }
  else {
    DADiskUnmount(disk, force ? kDADiskUnmountOptionForce : kDADiskUnmountOptionDefault,
                  requestAnswered, &request);
  }
  dispatch_semaphore_wait(request.answered, DISPATCH_TIME_FOREVER);
  DASessionSetDispatchQueue(session, NULL);
  dispatch_release(queue);
  dispatch_release(request.answered);
  CFRelease(disk);
  CFRelease(session);
  return request.status;
}
