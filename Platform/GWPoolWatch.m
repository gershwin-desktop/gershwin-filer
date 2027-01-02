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

@interface GWUnopenedDisk ()
@property (nonatomic, readwrite) GWPoolReason reason;
@property (nonatomic, readwrite) BOOL waiting;
@end

@implementation GWUnopenedDisk

- (instancetype)initWithDisk:(NSString *)disk name:(NSString *)name reason:(GWPoolReason)reason
{
  self = [super init];
  if (self != nil) {
    _disk = [disk copy];
    _name = [name copy] ?: @"";
    _reason = reason;
    _waiting = YES;
  }
  return self;
}

- (void)turnOutDamaged
{
  self.reason = GWPoolReasonDamaged;
}

- (NSString *)alertTitle
{
  BOOL named = [_name length] > 0;

  if (_reason == GWPoolReasonForeign) {
    return named
               ? [NSString stringWithFormat:GWLocalized(
                                                @"The disk \"%@\" was used with another computer.",
                                                @"alert title"),
                                            _name]
               : GWLocalized(@"A disk was used with another computer.", @"alert title");
  }
  return named ? [NSString stringWithFormat:GWLocalized(@"The disk \"%@\" could not be read.",
                                                        @"alert title"),
                                            _name]
               : GWLocalized(@"A disk could not be read.", @"alert title");
}

- (NSString *)alertText
{
  if (_reason == GWPoolReasonForeign) {
    return GWLocalized(@"Open it read-only, or Eject it.", @"alert");
  }
  return GWLocalized(@"Eject it, then plug it in again. If this keeps happening, it may need "
                     @"repair on a computer that uses ZFS.",
                     @"alert");
}

- (NSArray *)alertChoices:(BOOL)othersInUse
{
  if (_reason == GWPoolReasonDamaged) {
    return @[ @(GWPoolChoiceEject), @(GWPoolChoiceIgnore) ];
  }
  return othersInUse ? @[ @(GWPoolChoiceOpenReadOnly), @(GWPoolChoiceEject), @(GWPoolChoiceIgnore) ]
                     : @[ @(GWPoolChoiceOpenReadOnly), @(GWPoolChoiceEject) ];
}

@end

NSString *GWPoolChoiceTitle(GWPoolChoice choice)
{
  switch (choice) {
    case GWPoolChoiceOpenReadOnly:
      return GWLocalized(@"Open Read-Only", @"button");
    case GWPoolChoiceEject:
      return GWLocalized(@"Eject", @"button");
    case GWPoolChoiceIgnore:
      break;
  }
  return GWLocalized(@"Ignore", @"button");
}

@implementation GWPoolWatch {
  NSString *_tool;
  NSPipe *_input; /* the tool ends when this is closed, so with this process too */
  void (^_handler)(GWUnopenedDisk *);
  /* Disks that are connected and were told of, will be, or need not be: disk ->
   * GWUnopenedDisk, or NSNull for one that was opened. */
  NSMutableDictionary *_known;
}

- (instancetype)initWithTool:(NSString *)tool
{
  self = [super init];
  if (self != nil) {
    _tool = [tool copy];
    _settleTime = 5;
    _known = [NSMutableDictionary dictionary];
  }
  return self;
}

- (void)start:(void (^)(GWUnopenedDisk *disk))handler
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
  for (NSString *disk in [_known allKeys]) {
    [self forget:disk];
  }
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

/* "foreign da0p1 name", "damaged da0p1 name", "unmounted da0p1 name",
 * "mounted da0p1" or "gone da0p1".  One that is just unmounted is no news: the
 * user did that, or it waits for the login. */
- (void)takeLine:(NSString *)line
{
  NSArray *words = [line componentsSeparatedByString:@" "];
  NSString *disk = [words count] > 1 ? [words objectAtIndex:1] : nil;
  NSString *event = [words firstObject];
  BOOL foreign = [event isEqual:@"foreign"];

  if (_handler == nil || [disk length] == 0) {
    return;
  }
  if ([event isEqual:@"gone"]) {
    [self forget:disk];
  }
  else if ([event isEqual:@"mounted"]) {
    [self forget:disk];
    [_known setObject:[NSNull null] forKey:disk];
  }
  else if ((foreign || [event isEqual:@"damaged"]) && [_known objectForKey:disk] == nil) {
    /* A daemon that starts again names all disks anew: one the user has been
     * told of, or unmounted, is no news. */
    NSString *name =
        [[words subarrayWithRange:NSMakeRange(2, [words count] - 2)] componentsJoinedByString:@" "];
    GWUnopenedDisk *unopened =
        [[GWUnopenedDisk alloc] initWithDisk:disk
                                        name:name
                                      reason:foreign ? GWPoolReasonForeign : GWPoolReasonDamaged];
    [_known setObject:unopened forKey:disk];
    [self performSelector:@selector(tellOf:)
               withObject:unopened
               afterDelay:_settleTime
                  inModes:@[
                    NSDefaultRunLoopMode, @"NSModalPanelRunLoopMode", @"NSEventTrackingRunLoopMode"
                  ]];
  }
}

- (void)forget:(NSString *)disk
{
  id known = [_known objectForKey:disk];

  if ([known isKindOfClass:[GWUnopenedDisk class]]) {
    [known setWaiting:NO];
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(tellOf:)
                                               object:known];
  }
  [_known removeObjectForKey:disk];
}

- (void)tellOf:(GWUnopenedDisk *)disk
{
  if (disk.waiting && _handler != nil) {
    _handler(disk);
  }
}

@end
