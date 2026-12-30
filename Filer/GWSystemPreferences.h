/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Opens a pane of System Preferences, where the settings of the system
 * live that menus here lead to: the Dock, the desktop picture and the
 * schedule of Rewind.  Where there is no System Preferences, the
 * Preferences window here has the first two itself (S-PREF-107) and is
 * shown instead. */

#import <Foundation/Foundation.h>

/* The bundle names of the panes, without the extension. */
extern NSString *const GWSystemPaneDock;
extern NSString *const GWSystemPaneDesktop;
extern NSString *const GWSystemPaneRewind;

@interface GWSystemPreferences : NSObject
/* Whether the pane can be shown; a menu leaves its item out if not. */
+ (BOOL)offersPane:(NSString *)pane;
+ (void)showPane:(NSString *)pane;
/* Where the panes are installed. */
+ (NSString *)panesFolder;
/* The pane's bundle in that folder, nil when it is not installed. */
+ (NSString *)pathOfPane:(NSString *)pane inFolder:(NSString *)folder;
@end
