/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* One icon that a view draws itself, as assistive tools and the UI tests see
 * it (S-SHELL-420).  The views have no subview per icon, so without these
 * a single icon has no name and no place outside of the view's drawing. */

#import <AppKit/AppKit.h>

@interface GWAccessibleItem : NSAccessibilityElement <NSAccessibilityElement>
/* identifier tells the item from the others of its view (its path); frame is
 * in screen coordinates. */
- (instancetype)initWithLabel:(NSString *)label
                   identifier:(NSString *)identifier
                        frame:(NSRect)frame
                       inView:(NSView *)view;

- (NSString *)accessibilityLabel;
- (NSString *)accessibilityRole;

@property (nonatomic, getter=isAccessibilitySelected) BOOL accessibilitySelected;
@end
