/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-C-0067 (S-VIEW-312): the places under the user's header are the
 * Desktop, the home folder and the standard user folders; a missing folder
 * is left out.  Each of them and each section can be turned off in the
 * Preferences (S-PREF-112). */

#import "GWSidebar.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWPreferencesDescriptions.h>

/* What GWSidebar.m takes from the rest of the application. */
NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

BOOL GWOpenSavedSearchItem(GWItem *item)
{
  return NO;
}

NSArray *GWSidebarBuiltInSearchTitles(void)
{
  return [NSArray array];
}

GWSearchSpec *GWSidebarBuiltInSearch(NSString *title, NSDate *now)
{
  return nil;
}

NSArray *GWSidebarSavedSearchPaths(void)
{
  return [NSArray array];
}

void GWSidebarRemoveSavedSearch(NSString *path) {}

NSString *const GWSidebarSearchesDidChangeNotification = @"GWSidebarSearchesDidChange";

/* Shows or hides a part of the sidebar as its switch does. */
static void Show(NSString *part, BOOL shown)
{
  GWSettingDescription *setting =
      [GWPreferencesDescriptions descriptionForKey:[@"SidebarShows" stringByAppendingString:part]];
  [GWPreferencesDescriptions setValue:@(shown) of:setting in:[NSUserDefaults standardUserDefaults]];
}

static NSArray *Titles(void)
{
  return [GWSidebarSections() valueForKey:@"title"];
}

static NSArray *UserPaths(void)
{
  for (NSDictionary *section in GWSidebarSections()) {
    if ([[section objectForKey:@"title"] isEqual:@"LOCAL USER"]) {
      return [[section objectForKey:@"rows"] valueForKey:@"path"];
    }
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *home = NSHomeDirectory();

  /* The home folder cannot be redirected (the toolkit reads it from the
   * account), so the real one is only looked at, never written. */
  START_SET("Q-C-0067 S-VIEW-312 the places of the user's header")
  NSArray *paths = UserPaths();
  PASS([paths containsObject:home], "the home folder is listed");
  NSArray *order = @[
    @"Desktop", @"", @"Applications", @"Documents", @"Downloads", @"Music", @"Pictures", @"Videos"
  ];
  NSMutableArray *want = [NSMutableArray array];
  for (NSString *name in order) {
    NSString *path = [name length] > 0 ? [home stringByAppendingPathComponent:name] : home;
    BOOL folder = NO;
    if ([name length] == 0 || ([files fileExistsAtPath:path isDirectory:&folder] && folder)) {
      [want addObject:path];
    }
  }
  PASS([paths isEqual:want],
       "the Desktop, the home folder and the standard folders in that order, the missing left out");
  END_SET("Q-C-0067 S-VIEW-312 the places of the user's header")

  START_SET("S-PREF-112 the sidebar shows what the user chose")
  PASS(![Titles() containsObject:@"DOMAINS"], "the domains are not shown by default");
  GWSidebar *sidebar = [[[GWSidebar alloc] initWithFrame:NSMakeRect(0, 0, 166, 200)] autorelease];
  Show(@"Domains", YES);
  NSArray *shown = [NSArray
      arrayWithObjects:@"LOCAL USER", @"DOMAINS", @"VOLUMES", @"SHARED", @"SEARCH FOR", nil];
  PASS([Titles() isEqual:shown], "turned on they stand under the user's places");
  NSString *disk = @"System Disk";
  PASS([[[sidebar rowDescriptions] valueForKey:@"title"] containsObject:disk],
       "an open sidebar lists the system disk");
  Show(@"Volumes", NO);
  PASS(![Titles() containsObject:@"VOLUMES"] &&
           ![[[sidebar rowDescriptions] valueForKey:@"title"] containsObject:disk],
       "the volumes turned off leave it at once");
  Show(@"Shared", NO);
  Show(@"Searches", NO);
  Show(@"Domains", NO);
  PASS([Titles() isEqual:[NSArray arrayWithObject:@"LOCAL USER"]],
       "so do the servers, the searches and the domains");
  Show(@"Home", NO);
  PASS(![UserPaths() containsObject:home], "the home folder can be hidden");
  for (NSString *part in @[
         @"Desktop", @"Applications", @"Documents", @"Downloads", @"Music", @"Pictures", @"Videos"
       ]) {
    Show(part, NO);
  }
  PASS([GWSidebarSections() count] == 0, "a header without a chosen place is not shown");
  [[NSUserDefaults standardUserDefaults]
      removePersistentDomainForName:[[NSProcessInfo processInfo] processName]];
  END_SET("S-PREF-112 the sidebar shows what the user chose")

  [pool release];
  return 0;
}
