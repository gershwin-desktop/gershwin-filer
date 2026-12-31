/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWEventBackend.h"
#import "GWEventStream.h"
#import "GWLeavingDisks.h"

static UInt64 GWLastEventId;

static UInt64 GWNextEventId(void)
{
  return __atomic_add_fetch(&GWLastEventId, 1, __ATOMIC_SEQ_CST);
}

id<GWEventBackend> GWMakeEventBackend(NSArray *paths, BOOL recursive, BOOL watchRoot)
{
  id<GWEventBackend> backend = GWMakeInotifyBackend(paths, recursive, watchRoot);
  if (backend == nil) {
    backend = GWMakeKqueueBackend(paths, recursive, watchRoot);
  }
  return backend;
}

Boolean GWEventStreamHasNativeBackend(void)
{
#if defined(__linux__) || defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__) ||   \
    defined(__DragonFly__)
  return 1;
#else
  return 0;
#endif
}

@interface GWEventStream : NSObject <RunLoopEvents>
@property (nonatomic) BOOL recursive;
@property (nonatomic, readonly) UInt64 latestId;
@property (nonatomic, readonly) NSArray *paths;
- (instancetype)initWithCallback:(FSEventStreamCallback)callback
                         context:(FSEventStreamContext *)context
                           paths:(NSArray *)paths
                         latency:(NSTimeInterval)latency
                           flags:(FSEventStreamCreateFlags)flags;
- (void)schedule:(NSRunLoop *)loop mode:(NSString *)mode;
- (void)unschedule:(NSRunLoop *)loop mode:(NSString *)mode;
- (BOOL)start;
- (void)stop;
- (void)invalidate;
- (void)flush;
- (void)followLeavingDisk:(NSString *)mountPoint;
@end

/* Windows has no backend with a descriptor, and its run loop waits for no
 * such thing. */
static void WatchDescriptor(NSRunLoop *loop, int fd, id<RunLoopEvents> watcher, NSString *mode)
{
#if !defined(_WIN32)
  [loop addEvent:(void *)(intptr_t)fd type:ET_RDESC watcher:watcher forMode:mode];
#endif
}

static void ForgetDescriptor(NSRunLoop *loop, int fd, NSString *mode)
{
#if !defined(_WIN32)
  [loop removeEvent:(void *)(intptr_t)fd type:ET_RDESC forMode:mode all:NO];
#endif
}

/* The streams that were started and still exist. */
static NSHashTable *StartedStreams(void)
{
  static NSHashTable *streams;
  @synchronized([GWEventStream class]) {
    if (streams == nil) {
      streams = [NSHashTable weakObjectsHashTable];
    }
  }
  return streams;
}

static void NoteStarted(GWEventStream *stream)
{
  NSHashTable *streams = StartedStreams();
  /* The table's look at a weak reference may leave the stream in the pool,
   * which would outlive its last release. */
  @autoreleasepool {
    @synchronized(streams) {
      [streams addObject:stream];
    }
  }
}

@implementation GWEventStream {
  FSEventStreamCallback _callback;
  void *_info;
  CFAllocatorReleaseCallBack _releaseInfo;
  NSTimeInterval _latency;
  FSEventStreamCreateFlags _flags;

  NSMutableArray *_loops; /* pairs of run loop and mode */
  id<GWEventBackend> _backend;
  BOOL _started;
  BOOL _held; /* started, but without watches: the disk is leaving */
  BOOL _invalidated;
  NSThread *_thread; /* where it was started, and so where it may change */

  NSMutableArray *_pendingPaths; /* in order of first arrival */
  NSMutableDictionary *_pendingFlags;
  NSMutableDictionary *_pendingIds;
  NSTimer *_deliveryTimer;
  NSTimer *_pollTimer;
  NSTimeInterval _lastDelivery;
}

- (instancetype)initWithCallback:(FSEventStreamCallback)callback
                         context:(FSEventStreamContext *)context
                           paths:(NSArray *)paths
                         latency:(NSTimeInterval)latency
                           flags:(FSEventStreamCreateFlags)flags
{
  self = [super init];
  if (self != nil) {
    _callback = callback;
    if (context != NULL) {
      _info = context->info;
      _releaseInfo = context->release;
      if (context->retain != NULL && _info != NULL) {
        context->retain(_info);
      }
    }
    _paths = [paths copy];
    _latency = latency < 0 ? 0 : latency;
    _flags = flags;
    _recursive = YES;
    _loops = [[NSMutableArray alloc] init];
    _pendingPaths = [[NSMutableArray alloc] init];
    _pendingFlags = [[NSMutableDictionary alloc] init];
    _pendingIds = [[NSMutableDictionary alloc] init];
    _lastDelivery = 0;
    _latestId = GWLastEventId;
  }
  return self;
}

- (void)dealloc
{
  [self stop];
  if (_releaseInfo != NULL && _info != NULL) {
    _releaseInfo(_info);
  }
}

#pragma mark - Run loops

- (NSUInteger)indexOfLoop:(NSRunLoop *)loop mode:(NSString *)mode
{
  for (NSUInteger i = 0; i < [_loops count]; i++) {
    NSArray *pair = [_loops objectAtIndex:i];
    if ([pair objectAtIndex:0] == loop && [[pair objectAtIndex:1] isEqual:mode]) {
      return i;
    }
  }
  return NSNotFound;
}

/* The descriptor is watched by the run loop itself, so events arrive on the
 * loop's thread with no helper thread; the backends' descriptors are all
 * ones the loop's poll can wait on. */
- (void)attach:(NSRunLoop *)loop mode:(NSString *)mode
{
  if (_backend == nil) {
    return;
  }
  int fd = [_backend descriptor];
  if (fd >= 0) {
    WatchDescriptor(loop, fd, self, mode);
  }
  else if (_pollTimer == nil) {
    /* No descriptor: ask the backend at the latency, but not more often
     * than once a second. */
    _pollTimer = [NSTimer timerWithTimeInterval:(_latency > 1.0 ? _latency : 1.0)
                                         target:self
                                       selector:@selector(poll:)
                                       userInfo:nil
                                        repeats:YES];
  }
  if (_pollTimer != nil) {
    [loop addTimer:_pollTimer forMode:mode];
  }
}

- (void)detach:(NSRunLoop *)loop mode:(NSString *)mode
{
  int fd = _backend != nil ? [_backend descriptor] : -1;
  if (fd >= 0) {
    ForgetDescriptor(loop, fd, mode);
  }
}

- (void)schedule:(NSRunLoop *)loop mode:(NSString *)mode
{
  if (_invalidated || loop == nil || mode == nil ||
      [self indexOfLoop:loop mode:mode] != NSNotFound) {
    return;
  }
  [_loops addObject:@[ loop, mode ]];
  if (_started) {
    [self attach:loop mode:mode];
  }
}

- (void)unschedule:(NSRunLoop *)loop mode:(NSString *)mode
{
  NSUInteger at = [self indexOfLoop:loop mode:mode];
  if (at == NSNotFound) {
    return;
  }
  if (_started) {
    [self detach:loop mode:mode];
  }
  [_loops removeObjectAtIndex:at];
}

#pragma mark - Start and stop

- (BOOL)start
{
  if (_started) {
    return YES;
  }
  if (_invalidated || [_loops count] == 0) {
    return NO;
  }
  _thread = [NSThread currentThread];
  NoteStarted(self);
  /* Noted before it is asked, so a disk that starts to leave now is seen
   * either here or by -followLeavingDisks. */
  if ([self isOnLeavingDisk]) {
    _held = YES;
  }
  else if (![self openWatches]) {
    return NO;
  }
  _started = YES;
  [self attachAll];
  /* Watches that could not be made below a root are reported now. */
  [self read];
  return YES;
}

- (void)attachAll
{
  for (NSArray *pair in _loops) {
    [self attach:[pair objectAtIndex:0] mode:[pair objectAtIndex:1]];
  }
}

- (BOOL)openWatches
{
  _backend =
      GWMakeEventBackend(_paths, _recursive, (_flags & kFSEventStreamCreateFlagWatchRoot) != 0);
  if (_backend == nil && !GWEventStreamHasNativeBackend()) {
    _backend = GWMakeStubBackend(_paths, _recursive, YES);
  }
  if (_backend == nil) {
    return NO;
  }
  if ((_flags & kFSEventStreamCreateFlagFileEvents) &&
      [_backend respondsToSelector:@selector(setNamesEntries:)]) {
    [_backend setNamesEntries:YES];
  }
  return YES;
}

- (void)closeWatches
{
  for (NSArray *pair in _loops) {
    [self detach:[pair objectAtIndex:0] mode:[pair objectAtIndex:1]];
  }
  [_pollTimer invalidate];
  _pollTimer = nil;
  [_backend close];
  _backend = nil;
}

- (BOOL)isOnLeavingDisk
{
  for (NSString *path in _paths) {
    if (GWDiskIsLeaving(path)) {
      return YES;
    }
  }
  return NO;
}

/* A stream on a disk that is about to be unmounted holds no watch there
 * (S-PLAT-617): on the BSDs a watched folder is an open one. */
- (void)followLeavingDisks
{
  if (!_started) {
    return;
  }
  BOOL leaving = [self isOnLeavingDisk];
  if (leaving && !_held) {
    _held = YES;
    [self closeWatches];
  }
  else if (!leaving && _held) {
    _held = NO;
    BOOL there = [self openWatches];
    if (there) {
      [self attachAll];
    }
    /* What happened meanwhile was seen by nobody. */
    FSEventStreamEventFlags missed = kFSEventStreamEventFlagMustScanSubDirs;
    if (!there && (_flags & kFSEventStreamCreateFlagWatchRoot)) {
      missed |= kFSEventStreamEventFlagRootChanged;
    }
    for (NSString *path in _paths) {
      [self record:path flags:missed];
    }
    [self armDelivery];
  }
}

- (void)followLeavingDisk:(NSString *)mountPoint
{
  for (NSString *path in _paths) {
    /* A thread that ended runs no loop, so its stream is dead too. */
    if (GWPathIsOnDisk(path, mountPoint) && ![_thread isFinished]) {
      [self performSelector:@selector(followLeavingDisks)
                   onThread:_thread
                 withObject:nil
              waitUntilDone:_thread == [NSThread currentThread]
                      modes:GWEventStreamModes()];
      return;
    }
  }
}

- (void)stop
{
  if (!_started) {
    return;
  }
  [self closeWatches];
  [_deliveryTimer invalidate];
  _deliveryTimer = nil;
  _started = NO;
  _held = NO;
  [_pendingPaths removeAllObjects];
  [_pendingFlags removeAllObjects];
  [_pendingIds removeAllObjects];
}

- (void)invalidate
{
  [self stop];
  [_loops removeAllObjects];
  _invalidated = YES;
}

#pragma mark - Events

- (void)receivedEvent:(void *)data
                 type:(RunLoopEventType)type
                extra:(void *)extra
              forMode:(NSString *)mode
{
  [self read];
}

- (void)poll:(NSTimer *)timer
{
  [self read];
}

- (void)read
{
  __weak GWEventStream *weakSelf = self;
  [_backend drain:^(NSString *path, FSEventStreamEventFlags flags) {
    [weakSelf record:path flags:flags];
  }];
  [self armDelivery];
}

/* Events for one path in one batch are one event with the flags joined. */
- (void)record:(NSString *)path flags:(FSEventStreamEventFlags)flags
{
  NSNumber *known = [_pendingFlags objectForKey:path];
  if (known == nil) {
    [_pendingPaths addObject:path];
    [_pendingIds setObject:@(GWNextEventId()) forKey:path];
    known = @0;
  }
  [_pendingFlags setObject:@([known unsignedIntValue] | flags) forKey:path];
}

/* Without NoDefer the first event of a burst waits one latency period, so
 * the burst is delivered as one batch.  With NoDefer an event after a quiet
 * period goes out at once and the rest of its burst waits. */
- (void)armDelivery
{
  if ([_pendingPaths count] == 0 || _deliveryTimer != nil) {
    return;
  }
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  BOOL quiet = now - _lastDelivery >= _latency;
  if (_latency <= 0 || ((_flags & kFSEventStreamCreateFlagNoDefer) && quiet)) {
    [self deliver];
    return;
  }
  _deliveryTimer = [NSTimer timerWithTimeInterval:_latency
                                           target:self
                                         selector:@selector(timerFired:)
                                         userInfo:nil
                                          repeats:NO];
  for (NSArray *pair in _loops) {
    [[pair objectAtIndex:0] addTimer:_deliveryTimer forMode:[pair objectAtIndex:1]];
  }
}

- (void)timerFired:(NSTimer *)timer
{
  _deliveryTimer = nil;
  [self deliver];
}

- (void)flush
{
  if (!_started) {
    return;
  }
  [self read];
  [_deliveryTimer invalidate];
  _deliveryTimer = nil;
  [self deliver];
}

- (void)deliver
{
  NSUInteger count = [_pendingPaths count];
  if (count == 0 || !_started) {
    return;
  }
  NSArray *paths = [_pendingPaths copy];
  FSEventStreamEventFlags *flags = malloc(count * sizeof(*flags));
  FSEventStreamEventId *ids = malloc(count * sizeof(*ids));
  for (NSUInteger i = 0; i < count; i++) {
    NSString *path = [paths objectAtIndex:i];
    flags[i] = [[_pendingFlags objectForKey:path] unsignedIntValue];
    ids[i] = [[_pendingIds objectForKey:path] unsignedLongLongValue];
    _latestId = ids[i];
  }
  [_pendingPaths removeAllObjects];
  [_pendingFlags removeAllObjects];
  [_pendingIds removeAllObjects];
  _lastDelivery = [NSDate timeIntervalSinceReferenceDate];

  if (_flags & kFSEventStreamCreateFlagUseCFTypes) {
    _callback((__bridge ConstFSEventStreamRef)self, _info, count, (__bridge void *)paths, flags,
              ids);
  }
  else {
    const char **cPaths = malloc(count * sizeof(*cPaths));
    for (NSUInteger i = 0; i < count; i++) {
      cPaths[i] = [[paths objectAtIndex:i] fileSystemRepresentation];
    }
    _callback((__bridge ConstFSEventStreamRef)self, _info, count, cPaths, flags, ids);
    free(cPaths);
  }
  free(flags);
  free(ids);
}

@end

void GWEventStreamsFollowLeavingDisks(NSString *mountPoint)
{
  NSHashTable *streams = StartedStreams();
  @autoreleasepool {
    NSArray *started;
    @synchronized(streams) {
      started = [streams allObjects];
    }
    for (GWEventStream *stream in started) {
      [stream followLeavingDisk:mountPoint];
    }
  }
}

#pragma mark - C interface

static GWEventStream *StreamOf(ConstFSEventStreamRef ref)
{
  return (__bridge GWEventStream *)ref;
}

FSEventStreamRef FSEventStreamCreate(CFAllocatorRef allocator, FSEventStreamCallback callback,
                                     FSEventStreamContext *context, CFArrayRef pathsToWatch,
                                     FSEventStreamEventId sinceWhen, CFTimeInterval latency,
                                     FSEventStreamCreateFlags flags)
{
  NSArray *watched = GW_NS_ARRAY(pathsToWatch);
  if (callback == NULL || ![watched isKindOfClass:[NSArray class]] || [watched count] == 0) {
    return NULL;
  }
  NSMutableArray *paths = [NSMutableArray array];
  for (id path in watched) {
    if (![path isKindOfClass:[NSString class]] || [path length] == 0) {
      return NULL;
    }
    /* Reported paths are plain: no trailing slash. */
    [paths addObject:[path length] > 1 ? [path stringByStandardizingPath] : path];
  }
  GWEventStream *stream = [[GWEventStream alloc] initWithCallback:callback
                                                          context:context
                                                            paths:paths
                                                          latency:latency
                                                            flags:flags];
  return (__bridge_retained FSEventStreamRef)stream;
}

void FSEventStreamRetain(FSEventStreamRef streamRef)
{
  (void)(__bridge_retained void *)StreamOf(streamRef);
}

void FSEventStreamRelease(FSEventStreamRef streamRef)
{
  (void)(__bridge_transfer id)streamRef;
}

void FSEventStreamScheduleWithRunLoop(FSEventStreamRef streamRef, CFRunLoopRef runLoop,
                                      CFStringRef runLoopMode)
{
  [StreamOf(streamRef) schedule:GW_NS_RUNLOOP(runLoop) mode:GW_NS_STRING(runLoopMode)];
}

void FSEventStreamUnscheduleFromRunLoop(FSEventStreamRef streamRef, CFRunLoopRef runLoop,
                                        CFStringRef runLoopMode)
{
  [StreamOf(streamRef) unschedule:GW_NS_RUNLOOP(runLoop) mode:GW_NS_STRING(runLoopMode)];
}

Boolean FSEventStreamStart(FSEventStreamRef streamRef)
{
  return [StreamOf(streamRef) start];
}

void FSEventStreamStop(FSEventStreamRef streamRef)
{
  [StreamOf(streamRef) stop];
}

void FSEventStreamInvalidate(FSEventStreamRef streamRef)
{
  [StreamOf(streamRef) invalidate];
}

void FSEventStreamFlushSync(FSEventStreamRef streamRef)
{
  [StreamOf(streamRef) flush];
}

FSEventStreamEventId FSEventStreamFlushAsync(FSEventStreamRef streamRef)
{
  [StreamOf(streamRef) flush];
  return [StreamOf(streamRef) latestId];
}

FSEventStreamEventId FSEventStreamGetLatestEventId(ConstFSEventStreamRef streamRef)
{
  return [StreamOf(streamRef) latestId];
}

CFArrayRef FSEventStreamCopyPathsBeingWatched(ConstFSEventStreamRef streamRef)
{
  return GW_CF_ARRAY([StreamOf(streamRef) paths]);
}

FSEventStreamEventId FSEventsGetCurrentEventId(void)
{
  return __atomic_load_n(&GWLastEventId, __ATOMIC_SEQ_CST);
}

void GWEventStreamSetRecursive(FSEventStreamRef streamRef, Boolean recursive)
{
  [StreamOf(streamRef) setRecursive:recursive != 0];
}
