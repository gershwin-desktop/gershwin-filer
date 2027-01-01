/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The transparent window over everything that the Dock's short animations
 * play in (S-PLAT-312).  It takes no click, has no shadow and is not
 * managed by the window manager.  frame is in device pixels, as a window's
 * frame is.  The caller orders it in and closes it. */

#import <AppKit/AppKit.h>

NSWindow *GWMakeOverlayWindow(NSRect frame);
