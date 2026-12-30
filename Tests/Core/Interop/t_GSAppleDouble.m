/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_GSAppleDouble.m - what GSAppleDouble makes of the simplest sidecars:
 * one it wrote itself, and ones no program writes.  A sidecar comes from
 * any disk that is plugged in, so a broken one must neither crash the
 * application nor make it read past the end of the file. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GSAppleDouble.h"

/* Appends the lowest count bytes of value, the highest of them first. */
static void Append(NSMutableData *data, uint32_t value, int count)
{
  while (count-- > 0) {
    uint8_t byte = (uint8_t)(value >> (8 * count));
    [data appendBytes:&byte length:1];
  }
}

/* A sidecar whose header names one entry, the FinderInfo, at offset. */
static NSMutableData *SidecarWithFinderInfo(uint32_t magic, uint32_t offset, uint32_t length)
{
  NSMutableData *sidecar = [NSMutableData data];
  Append(sidecar, magic, 4);
  Append(sidecar, 0x00020000, 4);
  [sidecar increaseLengthBy:16];
  Append(sidecar, 1, 2);
  Append(sidecar, 9, 4);
  Append(sidecar, offset, 4);
  Append(sidecar, length, 4);
  return sidecar;
}

static GSAppleDouble *Parsed(NSData *sidecar)
{
  return [[[GSAppleDouble alloc] initWithData:sidecar] autorelease];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  const uint32_t Magic = 0x00051607, HeaderLength = 38;

  START_SET("AppleDouble sidecars, whole and broken")
    NSMutableData *info = [NSMutableData data];
    for (uint32_t i = 0; i < 32; i++) {
      Append(info, 0xA0 + i, 1);
    }

    GSAppleDouble *written = [[[GSAppleDouble alloc] init] autorelease];
    [written setFinderInfo:info];
    PASS_EQUAL([Parsed([written appleDoubleData]) finderInfo], info,
               "the FinderInfo comes back from the sidecar it was written to")

    NSMutableData *whole = SidecarWithFinderInfo(Magic, HeaderLength, 32);
    [whole appendData:info];
    PASS_EQUAL([Parsed(whole) finderInfo], info, "a sidecar made by hand is read")

    PASS(Parsed([NSData data]) == nil, "an empty file is no sidecar")
    NSMutableData *foreign = SidecarWithFinderInfo(0x12345678, HeaderLength, 32);
    [foreign appendData:info];
    PASS(Parsed(foreign) == nil, "a file with another magic number is no sidecar")

    PASS([Parsed(SidecarWithFinderInfo(Magic, HeaderLength, 32)) finderInfo] == nil,
         "an entry behind the end of the file is left out")
    /* The end of this entry is 0x10 when it is added up in 32 bits, which
     * lies within the file. */
    PASS([Parsed(SidecarWithFinderInfo(Magic, 0xFFFFFFF0, 0x20)) finderInfo] == nil,
         "an entry whose end does not fit 32 bits is left out")
  END_SET("AppleDouble sidecars, whole and broken")

  [pool release];
  return 0;
}
