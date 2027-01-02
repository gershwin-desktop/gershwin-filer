/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPoolWatch.h"
#import "GWLocalization.h"
#import <GWCoreServices/GWTaskLaunch.h>

NSString *const GWPoolBundlePath = @"/System/Library/Filesystems/zfs.fs";

NSString *GWPoolWatchTool(NSString *bundlePath, NSString * (^locator)(NSString *name))
{
  return [[NSFileManager defaultManager] fileExistsAtPath:bundlePath] ? locator(@"gw-diskarb")
                                                                      : nil;
}

NSString *GWUnopenedPoolTitle(NSString *name)
{
  return [name length] > 0
             ? [NSString stringWithFormat:GWLocalized(@"The disk \"%@\" could not be opened.",
                                                      @"alert title"),
                                          name]
             : GWLocalized(@"A disk could not be opened.", @"alert title");
}

NSString *GWUnopenedPoolText(void)
{
  /* The system does not say which it was. */
  return GWLocalized(@"This is a ZFS disk.  It may have been used on another computer and not "
                     @"ejected there, or it may be damaged or incomplete.  Nothing on it was "
                     @"changed.\n\nIf it works on the other computer, eject it there and "
                     @"connect it here again.",
                     @"alert");
}

@implementation GWPoolWatch {
  NSString *_tool;
  NSPipe *_input; /* the tool ends when this is closed, so with this process too */
  void (^_handler)(NSString *, NSString *);
  NSMutableSet *_known;          /* disks with a pool that are connected */
  NSMutableDictionary *_waiting; /* disk -> name, not told yet */
}

- (instancetype)initWithTool:(NSString *)tool
{
  self = [super init];
  if (self != nil) {
    _tool = [tool copy];
    _settleTime = 5;
    _known = [NSMutableSet set];
    _waiting = [NSMutableDictionary dictionary];
  }
  return self;
}

- (void)start:(void (^)(NSString *disk, NSString *name))handler
{
  if (_tool == nil || _handler != nil) {
    return;
  }
  _handler = [handler copy];
  _input = [NSPipe pipe];
  [NSThread detachNewThreadSelector:@selector(readTool:) toTarget:self withObject:_input];
}

- (void)stop
{
  _handler = nil;
  for (NSString *disk in [_waiting allKeys]) {
    [self forgetWaiting:disk];
  }
  [_known removeAllObjects];
  [[_input fileHandleForWriting] closeFile];
  _input = nil;
}

/* On a thread of its own, which waits for the tool's lines. */
- (void)readTool:(NSPipe *)input
{
  @autoreleasepool {
    NSArray *modes =
        @[ NSDefaultRunLoopMode, @"NSModalPanelRunLoopMode", @"NSEventTrackingRunLoopMode" ];
    NSTask *task = [[NSTask alloc] init];
    NSPipe *output = [NSPipe pipe];
    NSMutableData *pending = [NSMutableData data];
    NSData *newline = [NSData dataWithBytes:"\n" length:1];

    [task setLaunchPath:_tool];
    [task setArguments:@[ @"pools" ]];
    [task setStandardInput:input];
    [task setStandardOutput:output];
    if (!GWLaunchTask(task, NULL)) {
      return;
    }
    for (BOOL more = YES; more;) {
      @autoreleasepool {
        NSData *data = [[output fileHandleForReading] availableData];
        NSRange end;
        more = [data length] > 0;
        [pending appendData:data];
        while ((end = [pending rangeOfData:newline
                                   options:0
                                     range:NSMakeRange(0, [pending length])])
                   .location != NSNotFound) {
          NSString *line =
              [[NSString alloc] initWithData:[pending subdataWithRange:NSMakeRange(0, end.location)]
                                    encoding:NSUTF8StringEncoding];
          [pending replaceBytesInRange:NSMakeRange(0, NSMaxRange(end)) withBytes:NULL length:0];
          if (line != nil) {
            [self performSelectorOnMainThread:@selector(takeLine:)
                                   withObject:line
                                waitUntilDone:NO
                                        modes:modes];
          }
        }
      }
    }
  }
}

/* "unmounted da0p1 name", "mounted da0p1" or "gone da0p1". */
- (void)takeLine:(NSString *)line
{
  NSArray *words = [line componentsSeparatedByString:@" "];
  NSString *disk = [words count] > 1 ? [words objectAtIndex:1] : nil;
  NSString *event = [words firstObject];

  if (_handler == nil || [disk length] == 0) {
    return;
  }
  if ([event isEqual:@"gone"]) {
    [_known removeObject:disk];
    [self forgetWaiting:disk];
  }
  else if ([event isEqual:@"mounted"]) {
    [_known addObject:disk];
    [self forgetWaiting:disk];
  }
  else if ([event isEqual:@"unmounted"] && ![_known containsObject:disk]) {
    /* A daemon that starts again names all disks anew: one the user has been
     * told of, or unmounted, is no news. */
    [_known addObject:disk];
    [_waiting setObject:[[words subarrayWithRange:NSMakeRange(2, [words count] - 2)]
                            componentsJoinedByString:@" "]
                 forKey:disk];
    [self performSelector:@selector(tellOf:)
               withObject:disk
               afterDelay:_settleTime
                  inModes:@[
                    NSDefaultRunLoopMode, @"NSModalPanelRunLoopMode", @"NSEventTrackingRunLoopMode"
                  ]];
  }
}

- (void)forgetWaiting:(NSString *)disk
{
  if ([_waiting objectForKey:disk] != nil) {
    [_waiting removeObjectForKey:disk];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(tellOf:) object:disk];
  }
}

- (void)tellOf:(NSString *)disk
{
  NSString *name = [_waiting objectForKey:disk];

  [_waiting removeObjectForKey:disk];
  if (name != nil && _handler != nil) {
    _handler(disk, name);
  }
}

@end
