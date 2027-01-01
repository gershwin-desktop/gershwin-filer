/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-DOCK-088: the frames of the puff and when it plays. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWDockPoof.h"
#import "GWImageDrawing.h"
#import "Testing.h"

static BOOL reducedMotion;

BOOL GWReducedMotion(void)
{
  return reducedMotion;
}

enum { Side = 96 };

/* How much of the frame is smoke, and whether its middle is. */
static CGFloat Cover(NSUInteger frame, BOOL *middle, BOOL *touchesEdge)
{
  NSBitmapImageRep *rep = GWBitmapByDrawing(NSMakeSize(Side, Side), ^{
    GWDrawDockPoofFrame(frame, NSMakeRect(0, 0, Side, Side));
  });
  NSUInteger smoke = 0;
  *touchesEdge = NO;
  for (NSInteger y = 0; y < Side; y++) {
    for (NSInteger x = 0; x < Side; x++) {
      BOOL set = [[rep colorAtX:x y:y] alphaComponent] > 0.5;
      smoke += set ? 1 : 0;
      if (set && (x == 0 || y == 0 || x == Side - 1 || y == Side - 1)) {
        *touchesEdge = YES;
      }
    }
  }
  *middle = [[rep colorAtX:Side / 2 y:Side / 2] alphaComponent] > 0.5;
  return (CGFloat)smoke / (Side * Side);
}

static NSUInteger VisibleWindows(void)
{
  NSUInteger count = 0;
  for (NSWindow *window in [NSApp windows]) {
    count += [window isVisible] ? 1 : 0;
  }
  return count;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-DOCK-088 the puff of a removed item")
  if (!StartApplicationServer()) {
    SKIP("no X server")
  }
  CGFloat cover[16] = { 0 };
  BOOL middle[16], edge[16], any = NO;
  for (NSUInteger i = 0; i < GWDockPoofFrameCount; i++) {
    cover[i] = Cover(i, &middle[i], &edge[i]);
    any = any || edge[i];
  }
  NSUInteger last = GWDockPoofFrameCount - 1;
  PASS(cover[1] > cover[0] && cover[0] > 0.03, "the smoke bursts out (%g, %g)", cover[0], cover[1]);
  PASS(cover[last] < cover[1] / 2 && cover[last] > 0, "and is nearly gone at the end (%g)",
       cover[last]);
  PASS(middle[0] && !middle[last], "it clears from the middle");
  PASS(!any, "no frame is cut off at the edge of its window");

  NSUInteger before = VisibleWindows();
  reducedMotion = YES;
  GWPlayDockPoof(NSMakeRect(100, 100, 48, 48));
  PASS(VisibleWindows() == before, "nothing plays with reduced motion");
  reducedMotion = NO;
  GWPlayDockPoof(NSZeroRect);
  PASS(VisibleWindows() == before, "nor for an item that had no place on the screen");
  GWPlayDockPoof(NSMakeRect(100, 100, 48, 48));
  PASS(VisibleWindows() == before + 1, "else it plays in a window of its own");
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.0]];
  PASS(VisibleWindows() == before, "which goes by itself");
  END_SET("S-DOCK-088 the puff of a removed item")
  [pool release];
  return 0;
}
