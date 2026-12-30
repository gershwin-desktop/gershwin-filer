/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-PREF-107: the Dock's menu and the desktop's menu lead to the panes of
 * System Preferences, or to the Preferences window where it has them. */

#import "GWLauncher.h"
#import "GWPreferencesWindow.h"
#import "GWSystemPreferences.h"
#import "Testing.h"
#import <GWCore/GWCore.h>

static NSString *Opened;
static NSString *OpenedWith;
static NSString *Shown;

@implementation GWLauncher
+ (BOOL)openFile:(NSString *)path withApplication:(NSString *)application
{
  Opened = [path copy];
  OpenedWith = [application copy];
  return YES;
}
@end

@implementation GWPreferencesWindow
+ (instancetype)sharedWindow
{
  static GWPreferencesWindow *shared;
  if (shared == nil) {
    shared = [[self alloc] initWithWindow:nil];
  }
  return shared;
}

- (void)showPane:(NSString *)pane
{
  Shown = [pane copy];
}
@end

static NSString *Folder;

/* The panes of a folder of the test's own. */
@interface Panes : GWSystemPreferences
@end

@implementation Panes
+ (NSString *)panesFolder
{
  return Folder;
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  Folder = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
  NSString *dock = [Folder stringByAppendingPathComponent:@"Dock.prefPane"];
  [[NSFileManager defaultManager] createDirectoryAtPath:dock
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];

  START_SET("S-PREF-107 a menu leads to the pane that has its settings")
  if ([[GWPreferencesDescriptions paneNames] containsObject:@"Desktop"]) {
    PASS([Panes offersPane:GWSystemPaneDock] && [Panes offersPane:GWSystemPaneDesktop],
         "both panes are offered, as the window here has the settings");
    [Panes showPane:GWSystemPaneDock];
    PASS_EQUAL(Shown, @"Desktop", "and its Desktop pane is shown");
    PASS(![Panes offersPane:GWSystemPaneRewind], "but it has none for the schedule of Rewind");
  }
  else {
    PASS([Panes offersPane:GWSystemPaneDock], "an installed pane is offered");
    PASS(![Panes offersPane:GWSystemPaneDesktop], "one that is not installed is not");
    PASS(![Panes offersPane:GWSystemPaneRewind], "nor is the one of Rewind");
    [Panes showPane:GWSystemPaneDock];
    PASS_EQUAL(Opened, dock, "the pane is opened");
    PASS_EQUAL(OpenedWith, @"SystemPreferences", "by System Preferences");
    PASS(Shown == nil, "and the window here stays as it is");
  }
  END_SET("S-PREF-107 a menu leads to the pane that has its settings")

  [[NSFileManager defaultManager] removeItemAtPath:Folder error:NULL];
  [pool release];
  return 0;
}
