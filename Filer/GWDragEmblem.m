/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDragEmblem.h"
#import "GWLinkArrow.h"
#import <GWPlatform/GWWindowServer.h>

/* Small enough to sit beside the pointer without covering the picture. */
static const CGFloat EmblemSide = 24;
/* Clear of the pointer's own arrow, so the emblem does not cover it. */
static const CGFloat EmblemGap = 12;
/* The copy badge is three quarters of the alias badge, centered in the window. */
static const CGFloat CopyBadgeSide = EmblemSide * 3 / 4;

GWDragEmblemKind GWDragEmblemForOperation(NSDragOperation operation)
{
  if (operation & NSDragOperationLink) {
    return GWDragEmblemAlias;
  }
  if (operation == NSDragOperationCopy) {
    return GWDragEmblemCopy;
  }
  /* A move shows no emblem, as in Mac OS X 10.5; a refused drop shows none. */
  return GWDragEmblemNone;
}

static NSImage *EmblemImage(GWDragEmblemKind kind)
{
  NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(EmblemSide, EmblemSide)];
  [image lockFocus];
  NSRect side = NSMakeRect(0, 0, EmblemSide, EmblemSide);
  [[NSColor clearColor] set];
  NSRectFill(side);
  if (kind == GWDragEmblemCopy) {
    CGFloat s = CopyBadgeSide;
    CGFloat o = (EmblemSide - s) / 2;
    NSRect disc = NSMakeRect(o, o, s, s);
    [[NSColor colorWithCalibratedRed:0.20 green:0.68 blue:0.27 alpha:1.0] set];
    [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(disc, 0.5, 0.5)] fill];
    NSBezierPath *plus = [NSBezierPath bezierPath];
    [plus setLineWidth:MAX(1, s / 8)];
    [plus moveToPoint:NSMakePoint(NSMidX(disc), NSMinY(disc) + s * 0.25)];
    [plus lineToPoint:NSMakePoint(NSMidX(disc), NSMaxY(disc) - s * 0.25)];
    [plus moveToPoint:NSMakePoint(NSMinX(disc) + s * 0.25, NSMidY(disc))];
    [plus lineToPoint:NSMakePoint(NSMaxX(disc) - s * 0.25, NSMidY(disc))];
    [[NSColor whiteColor] set];
    [plus stroke];
  }
  else if (kind == GWDragEmblemAlias) {
    /* The badge the views put on links and aliases (S-ALIAS-206), drawn at
     * the size of the views' own badge on a 16 point icon, scaled up. */
    NSAffineTransform *scale = [NSAffineTransform transform];
    [scale scaleBy:EmblemSide / 16];
    [scale concat];
    GWDrawLinkArrow(NSMakeRect(0, 0, 16, 16));
    [scale invert];
    [scale concat];
  }
  [image unlockFocus];
  return image;
}


/* Draws the badge itself: an image view did not repaint the window when its
 * image changed, so the emblem kept the picture it had first. */
@interface GWDragEmblemView : NSView
@property (nonatomic, strong) NSImage *badge;
@end
@implementation GWDragEmblemView
- (void)drawRect:(NSRect)r
{
  [[NSColor clearColor] set];
  NSRectFill(self.bounds);
  if (self.badge != nil) {
    [self.badge drawInRect:self.bounds fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0];
  }
}
@end

@implementation GWDragEmblem

static NSWindow *emblemWindow;
static GWDragEmblemView *emblemView;
static GWDragEmblemKind shownKind = GWDragEmblemNone;
static NSTimer *followTimer;
static GWDragEmblemRefresh refreshBlock;

/* Short enough that a key pressed with the pointer still shows at once. */
static const NSTimeInterval FollowInterval = 0.1;

+ (void)ensureWindow
{
  if (emblemWindow != nil) {
    return;
  }
  emblemWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, EmblemSide, EmblemSide)
                                             styleMask:NSBorderlessWindowMask
                                               backing:NSBackingStoreBuffered
                                                 defer:NO];
  [emblemWindow setOpaque:NO];
  [emblemWindow setBackgroundColor:[NSColor clearColor]];
  [emblemWindow setHasShadow:NO];
  /* The Trash flight overlay's level: a window above the managed windows
   * that the window manager does not decorate. */
  [emblemWindow setLevel:NSPopUpMenuWindowLevel];
  /* The drop goes to the views under the pointer, never to the emblem. */
  [emblemWindow setIgnoresMouseEvents:YES];
  [emblemWindow setReleasedWhenClosed:NO];
  emblemView = [[GWDragEmblemView alloc] initWithFrame:NSMakeRect(0, 0, EmblemSide, EmblemSide)];

  [emblemWindow setContentView:emblemView];
  [[GWWindowServer sharedServer] makeDragImageWindow:emblemWindow];
  /* No window manager or shadow for the emblem, as for the drag picture. */
}

+ (void)placeAtScreenPoint:(NSPoint)point
{
  /* Screen coordinates grow upward, so the emblem sits below the pointer. */
  [emblemWindow setFrameOrigin:NSMakePoint(point.x + EmblemGap,
                                           point.y - EmblemGap - EmblemSide)];
}

/* Moves the emblem with the pointer and asks the drag again, so the emblem
 * follows the keys and the place under the pointer even when the toolkit
 * sends no new update. */
+ (void)follow
{
  [self placeAtScreenPoint:[NSEvent mouseLocation]];
  if (refreshBlock != nil) {
    refreshBlock();
  }
}

+ (void)showOperation:(NSDragOperation)operation
        atScreenPoint:(NSPoint)point
              refresh:(GWDragEmblemRefresh)refresh
{
  GWDragEmblemKind kind = GWDragEmblemForOperation(operation);
  if (kind == GWDragEmblemNone) {
    [self hide];
    return;
  }
  [self ensureWindow];
  if (kind != shownKind) {
    NSImage *image = EmblemImage(kind);
    emblemView.badge = image;
    [emblemView setNeedsDisplay:YES];
    shownKind = kind;
  }
  refreshBlock = [refresh copy];
  [self placeAtScreenPoint:point];
  [emblemWindow orderFrontRegardless];
  [emblemWindow display];
  if (followTimer == nil) {
    followTimer = [NSTimer timerWithTimeInterval:FollowInterval
                                          target:self
                                        selector:@selector(follow)
                                        userInfo:nil
                                         repeats:YES];
    /* The drag runs in its own run loop mode, where a default timer stops. */
    [[NSRunLoop currentRunLoop] addTimer:followTimer forMode:NSRunLoopCommonModes];
  }
}

+ (void)hide
{
  shownKind = GWDragEmblemNone;
  refreshBlock = nil;
  [followTimer invalidate];
  followTimer = nil;
  [emblemWindow orderOut:nil];
}

@end
