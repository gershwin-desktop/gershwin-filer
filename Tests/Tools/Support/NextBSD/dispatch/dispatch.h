/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The part of libdispatch that gw-diskarb uses, for t_DiskRequest.m.  Under
 * names of its own: Foundation may run on a real libdispatch, which the test's
 * functions must not stand in for. */

#ifndef GW_TEST_DISPATCH_H
#define GW_TEST_DISPATCH_H

#include <stdint.h>

#define dispatch_queue_t GWTestQueue
#define dispatch_semaphore_t GWTestSemaphore
#define dispatch_queue_create GWTestQueueCreate
#define dispatch_semaphore_create GWTestSemaphoreCreate
#define dispatch_semaphore_signal GWTestSemaphoreSignal
#define dispatch_semaphore_wait GWTestSemaphoreWait
#define dispatch_release GWTestRelease
#undef DISPATCH_TIME_FOREVER
#define DISPATCH_TIME_FOREVER (~0ull)

typedef void *dispatch_queue_t;
typedef void *dispatch_semaphore_t;

dispatch_queue_t dispatch_queue_create(const char *label, void *attributes);
dispatch_semaphore_t dispatch_semaphore_create(long value);
long dispatch_semaphore_signal(dispatch_semaphore_t semaphore);
long dispatch_semaphore_wait(dispatch_semaphore_t semaphore, uint64_t timeout);
void dispatch_release(void *object);

#endif
