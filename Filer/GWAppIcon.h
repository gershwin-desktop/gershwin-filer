/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The application's icon (S-DOCK-011): the Filer picture of the
 * bundle (Resources/Filer.png), redrawn as a square bitmap, because the
 * Dock and the menu scale a bitmap smoothly and a 500 pixel picture is far
 * larger than any size they show. */

#import <AppKit/AppKit.h>

/* The side of the icon the application sets for itself. */
enum { GWFilerIconPixels = 128 };

/* picture as a square bitmap of pixels on a side, scaled to fill it. */
NSImage *GWFilerIconFromImage(NSImage *picture, NSInteger pixels);

/* The bundle's Filer picture as a square bitmap of pixels on a side. */
NSImage *GWFilerIcon(NSInteger pixels);

/* The same from the renderings kept between starts (S-SHELL-361), nil when
 * it is not kept or the bundle's picture has changed since; GWFilerIcon
 * keeps what it draws. */
NSImage *GWKeptFilerIcon(NSInteger pixels);
