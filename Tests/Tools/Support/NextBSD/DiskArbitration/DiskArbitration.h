/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The part of NextBSD's Disk Arbitration that gw-diskarb asks with, for
 * t_DiskRequest.m on systems without it.  Names and values are documented;
 * the test implements the functions. */

#ifndef GW_TEST_DISK_ARBITRATION_H
#define GW_TEST_DISK_ARBITRATION_H

#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>

typedef const void *DASessionRef;
typedef const void *DADiskRef;
typedef const void *DADissenterRef;
typedef int DAReturn;

enum {
  kDAReturnSuccess = 0,
  kDAReturnBusy = (int)0xF8DA0002,
  kDAReturnNotMounted = (int)0xF8DA0007,
  kDAReturnNotPermitted = (int)0xF8DA0008,
  kDAReturnNotPrivileged = (int)0xF8DA0009,
  kDAReturnUnsupported = (int)0xF8DA000C
};
enum { kDADiskUnmountOptionDefault = 0, kDADiskUnmountOptionForce = 0x00080000 };
enum { kDADiskEjectOptionDefault = 0 };
enum { kDADiskMountOptionDefault = 0 };

extern CFStringRef kDADiskDescriptionVolumeKindKey;
extern CFStringRef kDADiskDescriptionVolumeNameKey;
extern CFStringRef kDADiskDescriptionVolumePathKey;

typedef void (*DADiskUnmountCallback)(DADiskRef disk, DADissenterRef dissenter, void *context);
typedef void (*DADiskEjectCallback)(DADiskRef disk, DADissenterRef dissenter, void *context);
typedef void (*DADiskMountCallback)(DADiskRef disk, DADissenterRef dissenter, void *context);

DASessionRef DASessionCreate(CFAllocatorRef allocator);
void DASessionSetDispatchQueue(DASessionRef session, dispatch_queue_t queue);
DADiskRef DADiskCreateFromBSDName(CFAllocatorRef allocator, DASessionRef session, const char *name);
DADiskRef DADiskCreateFromVolumePath(CFAllocatorRef allocator, DASessionRef session, CFURLRef path);
const char *DADiskGetBSDName(DADiskRef disk);
DADiskRef DADiskCopyWholeDisk(DADiskRef disk);
CFDictionaryRef DADiskCopyDescription(DADiskRef disk);
void DADiskUnmount(DADiskRef disk, uint32_t options, DADiskUnmountCallback callback, void *context);
void DADiskEject(DADiskRef disk, uint32_t options, DADiskEjectCallback callback, void *context);
void DADiskMountWithArguments(DADiskRef disk, CFURLRef path, uint32_t options,
                              DADiskMountCallback callback, void *context, CFStringRef arguments[]);
typedef void (*DADiskAppearedCallback)(DADiskRef disk, void *context);
typedef void (*DADiskDisappearedCallback)(DADiskRef disk, void *context);
typedef void (*DADiskDescriptionChangedCallback)(DADiskRef disk, CFArrayRef keys, void *context);
void DARegisterDiskAppearedCallback(DASessionRef session, CFDictionaryRef match,
                                    DADiskAppearedCallback callback, void *context);
void DARegisterDiskDisappearedCallback(DASessionRef session, CFDictionaryRef match,
                                       DADiskDisappearedCallback callback, void *context);
void DARegisterDiskDescriptionChangedCallback(DASessionRef session, CFDictionaryRef match,
                                              CFArrayRef watch,
                                              DADiskDescriptionChangedCallback callback,
                                              void *context);
DAReturn DADissenterGetStatus(DADissenterRef dissenter);
CFStringRef DADissenterGetStatusString(DADissenterRef dissenter);

#endif
