/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#include "GWDiskArbitration.h"

#include <CoreFoundation/CoreFoundation.h>

#include <stdio.h>
#include <string.h>

/* The daemon's name for the file system of a pool (zfs.fs). */
static const char *const PoolKind = "zfs";

static int copyText(CFDictionaryRef description, CFStringRef key, char *text, CFIndex size)
{
  CFStringRef value = CFDictionaryGetValue(description, key);

  return value != NULL && CFStringGetCString(value, text, size, kCFStringEncodingUTF8);
}

static int describesPool(CFDictionaryRef description)
{
  char kind[32] = "";

  return copyText(description, kDADiskDescriptionVolumeKindKey, kind, sizeof(kind)) &&
         strcmp(kind, PoolKind) == 0;
}

int GWDiskHoldsPool(DADiskRef disk)
{
  CFDictionaryRef description = DADiskCopyDescription(disk);
  int holds = description != NULL && describesPool(description);

  if (description != NULL) {
    CFRelease(description);
  }
  return holds;
}

/* The line for a pool that is not mounted, or nothing. */
static void printUnmounted(const char *event, const char *name, CFDictionaryRef description)
{
  char label[256] = "", refusal[32] = "";
  const char *state = "unmounted";

  /* NextBSD's own key, in no header: why the last mount failed.  It comes
   * after the disk when the mount waited for the login. */
  if (copyText(description, CFSTR("DAVolumeMountRefusal"), refusal, sizeof(refusal))) {
    state = strcmp(refusal, "foreign") == 0 ? "foreign" : "damaged";
  }
  else if (strcmp(event, "appeared") != 0) {
    return;
  }
  copyText(description, kDADiskDescriptionVolumeNameKey, label, sizeof(label));
  /* The name must not end the line. */
  label[strcspn(label, "\r\n")] = '\0';
  printf("%s %s %s\n", state, name, label);
}

void GWDiskPrintPool(const char *event, DADiskRef disk)
{
  const char *name = DADiskGetBSDName(disk);
  CFDictionaryRef description;

  /* A mount that is a disk of its own is named by its path. */
  if (name == NULL || name[0] == '/') {
    return;
  }
  if (strcmp(event, "disappeared") == 0) {
    printf("gone %s\n", name);
    fflush(stdout);
    return;
  }
  description = DADiskCopyDescription(disk);
  if (description == NULL) {
    return;
  }
  if (describesPool(description)) {
    if (CFDictionaryGetValue(description, kDADiskDescriptionVolumePathKey) != NULL) {
      printf("mounted %s\n", name);
    }
    else {
      printUnmounted(event, name, description);
    }
    fflush(stdout);
  }
  CFRelease(description);
}
