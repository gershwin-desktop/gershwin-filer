/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The part of CoreFoundation that gw-diskarb uses, for t_DiskRequest.m on
 * systems without Disk Arbitration.  Objects are Foundation's, or nothing at
 * all; the test implements the functions. */

#ifndef GW_TEST_CORE_FOUNDATION_H
#define GW_TEST_CORE_FOUNDATION_H

#include <stdint.h>

typedef const void *CFTypeRef;
typedef const void *CFAllocatorRef;
typedef const void *CFURLRef;
typedef const void *CFStringRef;
typedef const void *CFDictionaryRef;
typedef const void *CFRunLoopRef;
typedef long CFIndex;
typedef unsigned char Boolean;
typedef uint8_t UInt8;
typedef uint32_t CFStringEncoding;

#define kCFStringEncodingUTF8 0x08000100
/* A literal of the system's compiler; here one of Objective-C. */
#define CFSTR(text) ((CFStringRef) @text)
#define kCFRunLoopDefaultMode ((CFStringRef)0)
#ifndef TRUE
#define TRUE 1
#endif

void CFRelease(CFTypeRef object);
const void *CFDictionaryGetValue(CFDictionaryRef dictionary, const void *key);
CFURLRef CFURLCreateFromFileSystemRepresentation(CFAllocatorRef allocator, const UInt8 *path,
                                                 CFIndex length, Boolean isDirectory);
Boolean CFURLGetFileSystemRepresentation(CFURLRef url, Boolean resolve, UInt8 *path, CFIndex size);
Boolean CFStringGetCString(CFStringRef string, char *text, CFIndex size, CFStringEncoding encoding);
CFRunLoopRef CFRunLoopGetCurrent(void);
void CFRunLoopRun(void);
void CFRunLoopStop(CFRunLoopRef loop);

#endif
