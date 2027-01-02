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

void GWDiskPrintPool(const char *event, DADiskRef disk)
{
  const char *name = DADiskGetBSDName(disk);
  CFDictionaryRef description;
  char kind[32] = "", label[256] = "";
  int mounted;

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
  if (copyText(description, kDADiskDescriptionVolumeKindKey, kind, sizeof(kind)) &&
      strcmp(kind, PoolKind) == 0) {
    mounted = CFDictionaryGetValue(description, kDADiskDescriptionVolumePathKey) != NULL;
    if (mounted) {
      printf("mounted %s\n", name);
    }
    else if (strcmp(event, "appeared") == 0) {
      copyText(description, kDADiskDescriptionVolumeNameKey, label, sizeof(label));
      /* The name must not end the line. */
      label[strcspn(label, "\r\n")] = '\0';
      printf("unmounted %s %s\n", name, label);
    }
    fflush(stdout);
  }
  CFRelease(description);
}
