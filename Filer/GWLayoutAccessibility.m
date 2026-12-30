/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The items of the icon, list and column views for assistive tools and the
 * UI tests (S-SHELL-420). */

#import "GWAccessibleItem.h"
#import "GWColumnLayout.h"
#import "GWIconLayout.h"
#import "GWItemCollectionController.h"
#import "GWListLayout.h"
#import <GWCore/GWItem.h>

/* Only the items in sight: a folder may hold very many, and one that is
 * scrolled away cannot be pointed at. */
static NSArray *ItemsInSight(NSView<GWLayoutView> *view)
{
  NSRect sight = [view visibleRect];
  NSMutableArray *elements = [NSMutableArray array];
  if ([view window] == nil || NSIsEmptyRect(sight)) {
    return elements;
  }
  for (GWItem *item in [view itemsInRect:sight]) {
    /* The icon, as its middle can always be pressed; between an icon and
     * its name there may be a gap. */
    NSRect icon = NSIntersectionRect([view rectOfPart:GWItemPartIcon forItem:item], sight);
    if (NSIsEmptyRect(icon)) {
      icon = NSIntersectionRect([view rectOfPart:GWItemPartWhole forItem:item], sight);
    }
    if (NSIsEmptyRect(icon)) {
      continue;
    }
    NSRect frame = [[view window] convertRectToScreen:[view convertRect:icon toView:nil]];
    GWAccessibleItem *element = [[GWAccessibleItem alloc] initWithLabel:item.displayName
                                                             identifier:item.path
                                                                  frame:frame
                                                                 inView:view];
    [element setAccessibilitySelected:[view.collection isSelected:item]];
    [elements addObject:element];
  }
  return elements;
}

@implementation GWIconLayout (Accessibility)
- (NSArray *)accessibilityChildren
{
  return ItemsInSight(self);
}
@end

@implementation GWListLayout (Accessibility)
- (NSArray *)accessibilityChildren
{
  return ItemsInSight(self);
}
@end

@implementation GWColumnLayout (Accessibility)
- (NSArray *)accessibilityChildren
{
  return ItemsInSight(self);
}
@end
