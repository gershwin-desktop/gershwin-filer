/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAccessibleItem.h"

@implementation GWAccessibleItem {
  NSString *_label;
  NSString *_identifier;
  NSRect _frame;
  __weak NSView *_view;
}

- (instancetype)initWithLabel:(NSString *)label
                   identifier:(NSString *)identifier
                        frame:(NSRect)frame
                       inView:(NSView *)view
{
  self = [super init];
  if (self != nil) {
    _label = [label copy];
    _identifier = [identifier copy];
    _frame = frame;
    _view = view;
  }
  return self;
}

- (NSString *)accessibilityLabel
{
  return _label;
}

- (NSString *)accessibilityIdentifier
{
  return _identifier;
}

- (NSRect)accessibilityFrame
{
  return _frame;
}

- (id)accessibilityParent
{
  return _view;
}

- (NSString *)accessibilityRole
{
  return NSAccessibilityImageRole;
}

- (BOOL)isAccessibilityFocused
{
  return NO;
}

@end
