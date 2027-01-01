/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Dock (Desktop.md section 2): a bar of tiles at one edge of the
 * primary monitor with the Filer tile, the kept and the running
 * applications, the kept folders and the Trash.  It starts and activates
 * applications, follows them to their end, magnifies under the pointer,
 * takes drops and keeps its configuration in the defaults. */

#import <AppKit/AppKit.h>

@protocol GWDockOwner <NSObject>
/* Opens a folder in a window, as a double click on it would. */
- (void)dockOpenFolder:(NSString *)path;
/* Shows path selected in its folder's window. */
- (void)dockRevealPath:(NSString *)path;
/* Ejects the volumes mounted at paths (a drop of disks on the Trash). */
- (void)dockEjectPaths:(NSArray *)paths;
@end

@class GWDockWindowController;

/* Draws the tiles and hands every event to its controller. */
@interface GWDockView : NSView
@property (nonatomic, weak) GWDockWindowController *controller;
@end

@interface GWDockWindowController : NSWindowController
/* Vends the icon service under GWDockIconServiceName. */
- (instancetype)init;
/* Vends it under serviceName instead: the name is one per user, so a
 * second Dock in the same session (a test) needs a name of its own. */
- (instancetype)initWithIconServiceName:(NSString *)serviceName;

@property (nonatomic, weak) id<GWDockOwner> dockOwner;
/* When something last changed on screen; the idle check waits for quiet. */
@property (nonatomic, readonly, strong) NSDate *lastActivity;

/* Shows the Dock with all its tiles, once (S-DOCK-062). */
- (void)showDock;
/* The application became active: the Dock is shown again (S-DOCK-007). */
- (void)applicationDidActivate;

/* A launcher entry update from the session bus for
 * application://name.desktop (S-DOCK-058, S-PLAT-706). */
- (void)launcherEntry:(NSString *)applicationID didUpdate:(NSDictionary *)properties;

/* The menu a right click at point (screen coordinates) opens, for the test
 * protocol; nil when there is none. */
- (NSMenu *)protocolMenuAtScreenPoint:(NSPoint)point;

/* The tiles in order for the test protocol and assistive tools: name, path,
 * running, kept (S-DOCK-016), frame (screen coordinates), and the badge
 * text, progress (-2 when hidden) and urgency. */
- (NSArray *)protocolTiles;

/* The Trash tile in screen coordinates, or NSZeroRect when it is
 * not on screen (S-OPS-409). */
- (NSRect)trashScreenFrame;

/* (S-DOCK-086) The ones of paths that Add to Dock would keep: applications
 * not kept yet, or none when something else is among paths. */
- (NSArray *)applicationsToKeepAmong:(NSArray *)paths;
/* Keeps them after the last application.  The answer is where each one's
 * icon will be (NSValue, screen coordinates, by path), empty when the Dock
 * is not on screen.  The tiles in it that are new open their room but show
 * no icon until -applicationsDidArrive:. */
- (NSDictionary *)keepApplications:(NSArray *)paths;
- (void)applicationsDidArrive:(NSArray *)paths;
@end
