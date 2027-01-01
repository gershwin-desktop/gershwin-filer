/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2027 Simon Peter
 */

/* What the browser makes of DNS-SD announcements (S-NET-003, S-NET-009),
 * with the announcements faked.  Nothing is sent. */

#import "GWNetwork.h"
#import "Testing.h"
#include <arpa/inet.h>
#include <netinet/in.h>

@interface FakeService : NSObject
{
@public
  NSString *type;
  NSString *name;
  NSString *address;
  int resolves;
}
@end

@implementation FakeService
- (NSString *)type { return type; }
- (NSString *)name { return name; }
- (NSString *)hostName { return [name stringByAppendingString:@".local."]; }
- (NSInteger)port { return 22; }
- (NSData *)TXTRecordData { return nil; }
- (NSArray *)addresses
{
  struct sockaddr_in v4;
  memset(&v4, 0, sizeof(v4));
  v4.sin_family = AF_INET;
  inet_pton(AF_INET, [address UTF8String], &v4.sin_addr);
  return [NSArray arrayWithObject:[NSData dataWithBytes:&v4 length:sizeof(v4)]];
}
- (void)setDelegate:(id)delegate {}
- (void)scheduleInRunLoop:(NSRunLoop *)loop forMode:(NSString *)mode {}
- (void)resolveWithTimeout:(NSTimeInterval)timeout { resolves++; }
- (void)stop {}
@end

static NSArray *Hosts;
static GWNetworkBrowser *browser;

static FakeService *Announce(NSString *type, NSString *name, NSString *address)
{
  FakeService *service = [[FakeService new] autorelease];
  service->type = [type copy];
  service->name = [name copy];
  service->address = [address copy];
  [(id)browser netServiceBrowser:nil didFindService:(id)service moreComing:NO];
  return service;
}

static void Spin(NSTimeInterval seconds)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while ([until timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:until];
  }
}

static NSArray *Names(void)
{
  Spin(0.1);
  return [Hosts valueForKey:@"name"] ?: [NSArray array];
}

static void Fresh(void)
{
  [browser release];
  Hosts = nil;
  browser = [[GWNetworkBrowser alloc] initWithHandler:^(NSArray *hosts) {
    [Hosts release];
    Hosts = [hosts copy];
  }];
  [browser setValue:[[[GWNetworkHostList alloc] initWithLocalAddresses:[NSArray array]
                                                             localName:nil] autorelease]
             forKey:@"list"];
  /* A round that never starts keeps the probes off the wire. */
  [browser setValue:[NSNumber numberWithBool:YES] forKey:@"roundRunning"];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  id delegate;

  START_SET("S-NET-009 a host stays while any of its announcements does")
  Fresh();
  delegate = browser;
  FakeService *wired = Announce(@"_sftp-ssh._tcp.", @"nas", @"192.0.2.2");
  FakeService *wireless = Announce(@"_sftp-ssh._tcp.", @"nas", @"192.0.2.2");
  [delegate netServiceDidResolveAddress:(id)wired];
  [delegate netServiceDidResolveAddress:(id)wireless];
  [delegate netServiceBrowser:nil didRemoveService:(id)wireless moreComing:NO];
  PASS_EQUAL(Names(), [NSArray arrayWithObject:@"nas"], "withdrawn on one interface only");
  [delegate netServiceBrowser:nil didRemoveService:(id)wired moreComing:NO];
  PASS_EQUAL(Names(), [NSArray array], "withdrawn on the last one");

  Fresh();
  delegate = browser;
  FakeService *sftp = Announce(@"_sftp-ssh._tcp.", @"pi", @"192.0.2.3");
  FakeService *smb = Announce(@"_smb._tcp.", @"pi", @"192.0.2.3");
  [delegate netServiceDidResolveAddress:(id)sftp];
  [delegate netServiceDidResolveAddress:(id)smb];
  [delegate netServiceBrowser:nil didRemoveService:(id)smb moreComing:NO];
  PASS_EQUAL(Names(), [NSArray arrayWithObject:@"pi"], "another service type keeps the host");

  Fresh();
  delegate = browser;
  FakeService *first = Announce(@"_sftp-ssh._tcp.", @"two", @"192.0.2.4");
  FakeService *second = Announce(@"_sftp-ssh._tcp.", @"two", @"198.51.100.4");
  [delegate netServiceDidResolveAddress:(id)first];
  [delegate netServiceDidResolveAddress:(id)second];
  [delegate netServiceBrowser:nil didRemoveService:(id)first moreComing:NO];
  [delegate netServiceBrowser:nil didRemoveService:(id)second moreComing:NO];
  PASS_EQUAL(Names(), [NSArray array], "no address of a two-homed host is left behind");
  END_SET("S-NET-009 a host stays while any of its announcements does")

  START_SET("S-NET-003 a host that is still starting is asked again")
  Fresh();
  delegate = browser;
  FakeService *slow = Announce(@"_sftp-ssh._tcp.", @"slow", @"192.0.2.5");
  FakeService *gone = Announce(@"_sftp-ssh._tcp.", @"gone", @"192.0.2.6");
  [delegate netService:(id)slow didNotResolve:nil];
  [delegate netService:(id)gone didNotResolve:nil];
  /* The Avahi backend reports a timeout as a stop, also of a resolved one. */
  FakeService *late = Announce(@"_sftp-ssh._tcp.", @"late", @"192.0.2.7");
  FakeService *found = Announce(@"_sftp-ssh._tcp.", @"found", @"192.0.2.8");
  [delegate netServiceDidStop:(id)late];
  [delegate netServiceDidResolveAddress:(id)found];
  [delegate netServiceDidStop:(id)found];
  [delegate netServiceBrowser:nil didRemoveService:(id)gone moreComing:NO];
  Spin(6.0);
  PASS(slow->resolves == 2, "an announced service that did not resolve is resolved again");
  PASS(gone->resolves == 1, "a withdrawn one is not");
  PASS(late->resolves == 2, "one that timed out is resolved again");
  PASS(found->resolves == 1, "a resolved one is left alone when its timer ends");
  END_SET("S-NET-003 a host that is still starting is asked again")

  [browser release];
  [pool release];
  return 0;
}
