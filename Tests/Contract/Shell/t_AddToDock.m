/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_AddToDock.m - S-DOCK-086: the context menu of an application offers Add
 * to Dock; its icon flies there in a window of its own while the item stays
 * in the folder, and the Dock keeps the application from then on,
 * until it is removed in a puff of smoke (S-DOCK-088). */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

static NSString *const Item = @"Add to Dock";

/* The windows shown on the screen. */
static NSSet *ShownWindows(void)
{
  NSMutableSet *ids = [NSMutableSet set];
  NSString *shown = ShSh(@"xdotool search --onlyvisible --name ''", NULL);
  for (NSString *line in [shown componentsSeparatedByString:@"\n"]) {
    if ([line length] > 0) {
      [ids addObject:line];
    }
  }
  return ids;
}

static NSDictionary *TileNamed(WTPClient *client, NSString *name)
{
  for (NSDictionary *tile in ShTiles(client)) {
    if ([[tile objectForKey:WTPTileName] isEqual:name]) {
      return tile;
    }
  }
  return nil;
}

static NSArray *MenuTitles(WTPClient *client, NSNumber *window, NSString *name)
{
  NSRect frame =
      NSRectFromString([ShItemNamed(client, window, name) objectForKey:WTPItemIconFrame]);
  NSString *point = NSStringFromPoint(NSMakePoint(NSMidX(frame), NSMidY(frame)));
  return [ShPlain([client.app contextMenuItemsAtPoint:point
                                             inWindow:window]) valueForKey:WTPMenuTitle];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Add to Dock")
  WTPClient *client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *folder = ShFixture(@"adddock");
  NSString *application = [folder stringByAppendingPathComponent:@"Wtpflyer.app"];
  [fm createDirectoryAtPath:[application stringByAppendingPathComponent:@"Resources"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  ShWrite([folder stringByAppendingPathComponent:@"note.txt"], @"note");
  NSNumber *window = [[client.app openFolder:folder newBrowser:NO] objectForKey:WTPKeyWindow];
  [client waitUntilIdle:10.0];
  [client.app setFrame:@"{{60, 200}, {480, 320}}" ofWindow:window];
  [client.app setViewType:WTPViewTypeIcon ofWindow:window];
  [client waitUntilIdle:10.0];

  PASS(![MenuTitles(client, window, @"note.txt") containsObject:Item],
       "a document is not offered Add to Dock")
  NSArray *titles = MenuTitles(client, window, @"Wtpflyer.app");
  PASS([titles containsObject:Item], "an application is (%s)", WTPStr(titles))

  NSSet *before = ShownWindows();
  NSRect frame = NSRectFromString(
      [ShItemNamed(client, window, @"Wtpflyer.app") objectForKey:WTPItemIconFrame]);
  PASS([WTPClient succeeded:[client.app performContextMenuItem:Item
                                                       atPoint:NSStringFromPoint(NSMakePoint(
                                                                   NSMidX(frame), NSMidY(frame)))
                                                      inWindow:window]],
       "Add to Dock is chosen")
  BOOL flew = NO;
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:3.0];
  while (!flew && [until timeIntervalSinceNow] > 0) {
    NSMutableSet *now = [[ShownWindows() mutableCopy] autorelease];
    [now minusSet:before];
    flew = [now count] > 0;
  }
  PASS(flew, "its icon flies in a window of its own")
  [NSThread sleepForTimeInterval:1.5];
  [client waitUntilIdle:10.0];
  PASS([ShownWindows() isSubsetOfSet:before], "which is gone when it has arrived")
  NSDictionary *tile = TileNamed(client, @"Wtpflyer");
  PASS(tile != nil && [[tile objectForKey:@"kept"] boolValue],
       "the Dock keeps the application (%s)", WTPStr(tile))
  PASS(ShItemNamed(client, window, @"Wtpflyer.app") != nil && [fm fileExistsAtPath:application],
       "the application stays in its folder")
  PASS(![MenuTitles(client, window, @"Wtpflyer.app") containsObject:Item],
       "and is not offered Add to Dock again")

  /* S-DOCK-088: and it goes in a puff of smoke. */
  NSNumber *dock =
      [[ShWindowsOfKind(client, WTPKindDock) firstObject] objectForKey:WTPWindowNumber];
  NSRect place = NSRectFromString([tile objectForKey:WTPTileFrame]);
  NSString *onTile = NSStringFromPoint(NSMakePoint(NSMidX(place), NSMidY(place)));
  before = ShownWindows();
  PASS([WTPClient succeeded:[client.app performContextMenuItem:@"Remove from Dock"
                                                       atPoint:onTile
                                                      inWindow:dock]],
       "S-DOCK-088 Remove from Dock is chosen")
  BOOL puffed = NO;
  until = [NSDate dateWithTimeIntervalSinceNow:3.0];
  while (!puffed && [until timeIntervalSinceNow] > 0) {
    NSMutableSet *now = [[ShownWindows() mutableCopy] autorelease];
    [now minusSet:before];
    puffed = [now count] > 0;
  }
  PASS(puffed, "S-DOCK-088 a puff plays in a window of its own")
  [NSThread sleepForTimeInterval:1.0];
  PASS([ShownWindows() isSubsetOfSet:before], "S-DOCK-088 which goes by itself")
  PASS(TileNamed(client, @"Wtpflyer") == nil, "S-DOCK-088 and the item is gone")
  [client.app closeWindow:window];
  [fm removeItemAtPath:folder error:NULL];
  END_SET("Add to Dock")

  [pool release];
  return 0;
}
