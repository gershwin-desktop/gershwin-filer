/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockPoof.h"
#import "GWOpenAnimation.h"
#import "GWOverlayWindow.h"
#import <GWPlatform/GWPlatform.h>

/* Few frames, each on the screen for a moment, read as a cartoon's puff; a
 * smooth fade of the same shapes reads as fog. */
static const NSTimeInterval FrameTime = 0.07;
/* The side of the picture against the icon's: room for the smoke to
 * spread. */
static const CGFloat Spread = 1.7;

/* One frame: how far the puffs are from the middle, how large they are and
 * how large the clear hole in the middle is (all as shares of the picture's
 * side), how far the puffs have turned, and how opaque they are. */
typedef struct {
  CGFloat distance;
  CGFloat radius;
  CGFloat hole;
  CGFloat turn; /* degrees */
  CGFloat opacity;
} PoofFrame;

/* The smoke bursts out, and the hole eats the puffs from the inside until
 * only thin arcs of them are left. */
static const PoofFrame Frames[] = {
  { 0.11, 0.13, 0, 0, 0.95 },        { 0.20, 0.16, 0, 9, 0.95 },
  { 0.27, 0.155, 0.17, 17, 0.90 },   { 0.325, 0.120, 0.315, 24, 0.75 },
  { 0.365, 0.085, 0.395, 29, 0.50 },
};
const NSUInteger GWDockPoofFrameCount = sizeof(Frames) / sizeof(Frames[0]);

/* The puffs around the middle: where each is, and how it differs from a
 * regular ring, so the cloud looks drawn by hand. */
typedef struct {
  CGFloat angle; /* degrees */
  CGFloat distance;
  CGFloat size;
} Puff;

static const Puff Puffs[] = {
  { 8, 1.00, 1.05 },   { 52, 0.90, 0.85 },  { 95, 1.06, 1.12 },  { 140, 0.94, 0.90 },
  { 183, 1.04, 1.00 }, { 226, 0.88, 1.15 }, { 270, 1.05, 0.88 }, { 318, 0.95, 1.08 },
};
static const int PuffCount = sizeof(Puffs) / sizeof(Puffs[0]);

/* A ragged ring around middle: a round hole would make the smoke a flower. */
static void AppendHole(NSBezierPath *path, NSPoint middle, CGFloat radius)
{
  enum { Steps = 72 };
  for (int i = 0; i < Steps; i++) {
    CGFloat angle = 2 * M_PI * i / Steps;
    CGFloat r = radius * (1 + 0.10 * sin(3 * angle + 0.7) + 0.06 * sin(7 * angle));
    NSPoint at = NSMakePoint(middle.x + cos(angle) * r, middle.y + sin(angle) * r);
    if (i == 0) {
      [path moveToPoint:at];
    }
    else {
      [path lineToPoint:at];
    }
  }
  [path closePath];
}

/* Fills the puffs of a frame in rect, each grown by grow points and moved
 * by shift, but for the hole, which shrinks as they grow. */
static void FillCloud(const PoofFrame *frame, NSRect rect, CGFloat grow, NSPoint shift)
{
  NSBezierPath *path = [NSBezierPath bezierPath];
  [path setWindingRule:NSNonZeroWindingRule];
  CGFloat side = NSWidth(rect);
  NSPoint middle = NSMakePoint(NSMidX(rect) + shift.x, NSMidY(rect) + shift.y);
  for (int i = 0; i < PuffCount; i++) {
    CGFloat angle = (Puffs[i].angle + frame->turn) * M_PI / 180;
    CGFloat distance = Puffs[i].distance * frame->distance * side;
    CGFloat radius = Puffs[i].size * frame->radius * side + grow;
    NSPoint at = NSMakePoint(middle.x + cos(angle) * distance, middle.y + sin(angle) * distance);
    if (radius > 0) {
      [path appendBezierPathWithOvalInRect:NSMakeRect(at.x - radius, at.y - radius, 2 * radius,
                                                      2 * radius)];
    }
  }
  if (frame->hole == 0) {
    CGFloat radius = frame->distance * side + grow;
    [path appendBezierPathWithOvalInRect:NSMakeRect(middle.x - radius, middle.y - radius,
                                                    2 * radius, 2 * radius)];
  }
  [NSGraphicsContext saveGraphicsState];
  if (frame->hole > 0) {
    NSBezierPath *outside = [NSBezierPath bezierPathWithRect:rect];
    AppendHole(outside, NSMakePoint(NSMidX(rect), NSMidY(rect)), frame->hole * side - grow);
    [outside setWindingRule:NSEvenOddWindingRule];
    [outside addClip];
  }
  [path fill];
  [NSGraphicsContext restoreGraphicsState];
}

void GWDrawDockPoofFrame(NSUInteger index, NSRect rect)
{
  const PoofFrame *frame = &Frames[MIN(index, GWDockPoofFrameCount - 1)];
  CGFloat line = MAX(NSWidth(rect) / 70, 0.75);
  /* The outline is the whole cloud in gray with a smaller one over it, so
   * the puffs run into each other; the shade is the same cloud once more,
   * moved up and to the left, where the light comes from. */
  [[NSColor colorWithCalibratedWhite:0.55 alpha:1] set];
  FillCloud(frame, rect, 0, NSZeroPoint);
  [[NSColor colorWithCalibratedWhite:0.84 alpha:1] set];
  FillCloud(frame, rect, -line, NSZeroPoint);
  [[NSColor whiteColor] set];
  FillCloud(frame, rect, -2.6 * line, NSMakePoint(-line, 1.2 * line));
}

@interface GWDockPoofView : NSView {
@public
  NSUInteger _frameIndex;
}
@end

@implementation GWDockPoofView

- (void)drawRect:(NSRect)dirty
{
  NSRect bounds = [self bounds];
  [[NSColor clearColor] set];
  NSRectFillUsingOperation(bounds, NSCompositeCopy);
  /* Drawn solid and laid down once at the frame's opacity: translucent
   * shapes over each other would show their overlaps. */
  NSImage *picture = [[NSImage alloc] initWithSize:bounds.size];
  [picture lockFocus];
  GWDrawDockPoofFrame(_frameIndex, NSMakeRect(0, 0, NSWidth(bounds), NSHeight(bounds)));
  [picture unlockFocus];
  [picture drawInRect:bounds
             fromRect:NSZeroRect
            operation:NSCompositeSourceOver
             fraction:Frames[_frameIndex].opacity];
}

@end

@interface GWDockPoof : NSObject
@end

@implementation GWDockPoof {
  NSWindow *_overlay;
  GWDockPoofView *_view;
}

- (void)playOver:(NSRect)icon
{
  CGFloat side = round(MAX(NSWidth(icon), NSHeight(icon)) * Spread);
  NSRect frame =
      NSMakeRect(round(NSMidX(icon) - side / 2), round(NSMidY(icon) - side / 2), side, side);
  _overlay = GWMakeOverlayWindow(frame);
  _view = [[GWDockPoofView alloc] initWithFrame:[[_overlay contentView] frame]];
  [_overlay setContentView:_view];
  [_overlay orderFront:nil];
  /* The timer holds the puff until its last frame has been shown. */
  NSTimer *timer = [NSTimer timerWithTimeInterval:FrameTime
                                           target:self
                                         selector:@selector(step:)
                                         userInfo:nil
                                          repeats:YES];
  for (NSString *mode in
       @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ]) {
    [[NSRunLoop currentRunLoop] addTimer:timer forMode:mode];
  }
}

- (void)step:(NSTimer *)timer
{
  if (_view->_frameIndex + 1 < GWDockPoofFrameCount) {
    _view->_frameIndex++;
    [_view setNeedsDisplay:YES];
    return;
  }
  [timer invalidate];
  [_overlay orderOut:nil];
  [_overlay close];
}

@end

void GWPlayDockPoof(NSRect icon)
{
  if (!NSIsEmptyRect(icon) && !GWReducedMotion()) {
    [[[GWDockPoof alloc] init] playOver:icon];
  }
}
