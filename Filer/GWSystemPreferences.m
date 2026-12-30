/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSystemPreferences.h"
#import "GWLauncher.h"
#import "GWPreferencesWindow.h"
#import <GWCore/GWCore.h>

NSString *const GWSystemPaneDock = @"Dock";
NSString *const GWSystemPaneDesktop = @"DesktopBackground";
NSString *const GWSystemPaneRewind = @"Rewind";

static NSString *const OwnPane = @"Desktop";

@implementation GWSystemPreferences

/* Whether the Preferences window here has the settings of the pane. */
+ (BOOL)hasOwnPane:(NSString *)pane
{
  return ![pane isEqualToString:GWSystemPaneRewind] &&
         [[GWPreferencesDescriptions paneNames] containsObject:OwnPane];
}

+ (NSString *)panesFolder
{
  NSString *library = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSSystemDomainMask,
                                                           YES) firstObject];
  return [library stringByAppendingPathComponent:@"Bundles"];
}

+ (NSString *)pathOfPane:(NSString *)pane inFolder:(NSString *)folder
{
  NSString *path =
      [[folder stringByAppendingPathComponent:pane] stringByAppendingPathExtension:@"prefPane"];
  return [[NSFileManager defaultManager] fileExistsAtPath:path] ? path : nil;
}

+ (BOOL)offersPane:(NSString *)pane
{
  return [self hasOwnPane:pane] || [self pathOfPane:pane inFolder:[self panesFolder]] != nil;
}

+ (void)showPane:(NSString *)pane
{
  if ([self hasOwnPane:pane]) {
    GWPreferencesWindow *preferences = [GWPreferencesWindow sharedWindow];
    [preferences showWindow:nil];
    [preferences showPane:OwnPane];
    [NSApp activateIgnoringOtherApps:YES];
    return;
  }
  NSString *path = [self pathOfPane:pane inFolder:[self panesFolder]];
  if (path != nil) {
    [GWLauncher openFile:path withApplication:@"SystemPreferences"];
  }
}

@end
