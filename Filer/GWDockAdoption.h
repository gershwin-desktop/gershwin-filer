/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Applications already running when Filer starts, found by their
 * windows (S-PLAT-504, S-PLAT-505).  Pure decisions over a reading of the
 * client list; the matching rule itself is GWApplicationMatcher's. */

#ifndef GW_DOCK_ADOPTION_H
#define GW_DOCK_ADOPTION_H

#import <Foundation/Foundation.h>

/* The folders applications are installed in: the Applications folders and,
 * for the parts of the desktop such as the menu bar, those of the core
 * services.  Without the latter their windows would pass for those of plain
 * X11 programs, and what their bundles ask for would go unread
 * (S-DOCK-012). */
NSArray *GWApplicationFolders(void);

/* The application bundles in these folders, one level deep. */
NSArray *GWInstalledApplicationPaths(void);

/* For each bundle of bundlePaths the process of the first window (a
 * GWClientWindow, skipping taskbar-less ones and ones with no process)
 * that belongs to that bundle alone: dictionaries "path" and "pid" (an
 * NSNumber).  A window whose class fits no bundle or several is left out
 * (S-PLAT-504). */
NSArray *GWAdoptionsForWindows(NSArray *windows, NSArray *bundlePaths);

/* S-PLAT-505: what of adoptions is still to be applied.  Nothing when the
 * scan that read them (scan) was superseded by current; entries whose
 * path already has a known process (knownPids, path to NSNumber) drop. */
NSArray *GWAdoptionsToApply(NSArray *adoptions,
                            NSUInteger scan,
                            NSUInteger current,
                            NSDictionary *knownPids);

/* S-PLAT-505: a launch notice for a tile that already knows its process is
 * ignored. */
BOOL GWLaunchNoticeIsRedundant(int knownPid);

/* S-DOCK-072: whether the start-up scan is made once more after delay, the
 * next of its back-off (S-PLAT-505).  The scans end when the back-off
 * reaches its cap: from then on every new window brings a scan by the
 * change of the window manager's list, and a Dock at rest scans nothing. */
BOOL GWStartupRescanIsDue(NSTimeInterval delay);

/* S-DOCK-071: the windows that were minimized when Filer started and
 * that the Dock shows as miniatures, in the client list's order, at most
 * limit: of windows (GWClientWindow objects) those that are minimized,
 * by _NET_WM_STATE_HIDDEN or, unmapped, by a WM_STATE of Iconic (iconic,
 * window numbers), that are no dialog, not of the process ownPid and not
 * in putAway (window numbers a Hide put away). */
NSArray *GWMinimizedWindowsToAdopt(NSArray *windows, NSSet *iconic, NSSet *putAway, int ownPid,
                                   NSUInteger limit);

#endif
