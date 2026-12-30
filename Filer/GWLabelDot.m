/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLabelDot.h"
#import "GWImageDrawing.h"
#import <GWCore/GWLabels.h>

NSColor *GWLabelColor(GWLabel label)
{
  NSArray *rgb = [GWLabels colorOfLabel:label];
  return [NSColor colorWithCalibratedRed:[[rgb objectAtIndex:0] doubleValue]
                                   green:[[rgb objectAtIndex:1] doubleValue]
                                    blue:[[rgb objectAtIndex:2] doubleValue]
                                   alpha:1];
}

NSImage *GWImageWithLabel(NSImage *image, GWLabel label)
{
  if (label == GWLabelNone || image == nil) {
    return image;
  }
  NSSize size = [image size];
  /* 10 and 2 points on a 64-point icon, as the icon view drew it before.
   * A smaller icon (a list row, a column) keeps a 10-point dot, as the old
   * application draws it there: scaled down it would be a speck. */
  CGFloat unit = MIN(size.width, size.height) / 64;
  CGFloat side = 10 * MAX(unit, 1), margin = 2 * unit;
  /* Kept for each labelled item, so it holds pixels, not an X window (S-PLAT-653). */
  return GWImageByDrawing(size, ^{
    GWDrawImageUpright(image, NSMakeRect(0, 0, size.width, size.height), 1.0);
    /* The rim keeps the dot visible on an icon of its own colour. */
    NSBezierPath *dot =
        [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(NSMakeRect(size.width - margin - side,
                                                                      margin, side, side),
                                                           0.5, 0.5)];
    [GWLabelColor(label) set];
    [dot fill];
    [[GWLabelColor(label) shadowWithLevel:0.4] set];
    [dot setLineWidth:1];
    [dot stroke];
  });
}
