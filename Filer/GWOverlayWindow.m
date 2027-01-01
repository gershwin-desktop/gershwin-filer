/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWOverlayWindow.h"
#import <GWPlatform/GWPlatform.h>

NSWindow *GWMakeOverlayWindow(NSRect frame)
{
  NSWindow *overlay = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 10, 10)
                                                  styleMask:NSBorderlessWindowMask
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
  /* A content rectangle would take the size for points (S-PLAT-206). */
  [overlay setFrame:frame display:NO];
  [overlay setReleasedWhenClosed:NO];
  [overlay setLevel:NSScreenSaverWindowLevel];
  [overlay setIgnoresMouseEvents:YES];
  [overlay setBackgroundColor:[NSColor clearColor]];
  [overlay setOpaque:NO];
  [overlay setHasShadow:NO];
  /* Before it is first shown: a managed window would get a drop shadow
   * around its whole rectangle. */
  GWWindowServer *server = [GWWindowServer sharedServer];
  [server setType:GWWindowTypeOverlay forWindow:[server windowIDForWindow:overlay]];
  return overlay;
}
