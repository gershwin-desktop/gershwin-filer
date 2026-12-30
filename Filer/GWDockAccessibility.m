/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The tiles of the Dock for assistive tools and the UI tests
 * (S-SHELL-420). */

#import "GWAccessibleItem.h"
#import "GWDockWindowController.h"

@interface GWDockAccessibleTile : GWAccessibleItem
/* Kept in the Dock when its application is not running. */
@property (nonatomic, getter=isDocked) BOOL docked;
@end

@implementation GWDockAccessibleTile
@end

@implementation GWDockView (Accessibility)
- (NSArray *)accessibilityChildren
{
  NSMutableArray *elements = [NSMutableArray array];
  for (NSDictionary *tile in [self.controller protocolTiles]) {
    GWDockAccessibleTile *element = [[GWDockAccessibleTile alloc]
        initWithLabel:[tile objectForKey:@"name"]
           /* A program without a file and a minimized window have no path. */
           identifier:[NSString stringWithFormat:@"%@|%@", [tile objectForKey:@"path"],
                                                 [tile objectForKey:@"name"]]
                frame:NSRectFromString([tile objectForKey:@"frame"])
               inView:self];
    [element setDocked:[[tile objectForKey:@"kept"] boolValue]];
    [elements addObject:element];
  }
  return elements;
}
@end
