/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The puff of smoke an item leaves in when it is removed from the Dock
 * (S-DOCK-088): a handful of drawn frames shown quickly, computed here from
 * circles, so there are no picture files. */

#import <AppKit/AppKit.h>

extern const NSUInteger GWDockPoofFrameCount;
/* Draws frame (from 0) of the puff into the square rect. */
void GWDrawDockPoofFrame(NSUInteger frame, NSRect rect);
/* Plays it over icon, the place of the icon that went (device pixels on the
 * screen).  Nothing plays with reduced motion or for an empty place. */
void GWPlayDockPoof(NSRect icon);
