/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Stand-ins for the operations engine and the preferences window that the
 * Dock's controller calls: they record what they are asked, and a package
 * is a folder with one of a few extensions. */

#import "DockControllerStubs.h"
#import "GWAppImageIcons.h"
#import "GWDesktopWindowController.h"
#import "GWLayoutHost.h"
#import "GWOpenWith.h"
#import "GWOperations.h"
#import "GWSidebar.h"
#import "GWSystemPreferences.h"

NSString *const GWDockReservationDidChangeNotification = @"GWDockReservationDidChange";
NSString *const GWDockEdgeKey = @"edge";
NSString *const GWDockThicknessKey = @"thickness";
NSString *const GWSidebarVolumesDidChangeNotification = @"GWSidebarVolumesDidChange";
NSString *const GWOperationsActivityNotification = @"GWOperationsActivity";

NSString *const GWAppImageIconDidArriveNotification = @"GWAppImageIconDidArrive";

/* The pictures the icon code of the windows gives the test's items; all
 * else has the system's. */
NSMutableDictionary *GWStubIcons(void)
{
  static NSMutableDictionary *icons;
  if (icons == nil) {
    icons = [[NSMutableDictionary alloc] init];
  }
  return icons;
}

NSImage *GWOwnIconForItem(GWItem *item, CGFloat size)
{
  return [GWStubIcons() objectForKey:item.path]
             ?: [[NSWorkspace sharedWorkspace] iconForFile:item.path];
}

NSMutableArray *GWStubTrashed(void)
{
  static NSMutableArray *paths;
  if (paths == nil) {
    paths = [[NSMutableArray alloc] init];
  }
  return paths;
}

NSMutableArray *GWStubNotedApplications(void)
{
  static NSMutableArray *paths;
  if (paths == nil) {
    paths = [[NSMutableArray alloc] init];
  }
  return paths;
}

/* The Dock only tells the application list of what it launches; the
 * stand-in records that and opens nothing, so the rest of the class is left
 * out on purpose. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
@implementation GWOpenWith
+ (void)noteApplication:(NSString *)path
{
  [GWStubNotedApplications() addObject:path];
}

+ (BOOL)openPaths:(NSArray *)paths withApplication:(NSString *)application
{
  if ([application isAbsolutePath]) {
    [self noteApplication:application];
  }
  return YES;
}
@end
#pragma clang diagnostic pop

@implementation GWOperations
@synthesize queue = _queue;
@synthesize host = _host;

+ (instancetype)sharedOperations
{
  static GWOperations *shared;
  if (shared == nil) {
    shared = [[self alloc] init];
  }
  return shared;
}

- (BOOL)isTrashFolder:(NSString *)path
{
  return NO;
}

+ (BOOL)isPackage:(NSString *)path
{
  NSString *extension = [path pathExtension];
  return [extension isEqualToString:@"app"] || [extension isEqualToString:@"bundle"];
}

+ (BOOL)hasPasteContent
{
  return NO;
}

- (void)trashPaths:(NSArray *)paths
{
  [GWStubTrashed() addObjectsFromArray:paths];
}

- (void)emptyTrash
{
}

- (void)watchStartupDisk
{
}
- (void)duplicatePaths:(NSArray *)paths
{
}
- (void)putBackPaths:(NSArray *)paths
{
}
- (BOOL)canPutBackPaths:(NSArray *)paths
{
  return NO;
}
- (BOOL)isInTrash:(NSString *)path
{
  return NO;
}
- (void)deletePaths:(NSArray *)paths
{
}
- (BOOL)trashHasItems
{
  return NO;
}
+ (NSString *)freeNewFolderNameIn:(NSString *)folder
{
  return @"New Folder";
}
- (void)newFolderIn:(NSString *)folder completion:(void (^)(NSString *path))done
{
}
- (NSString *)renameRefusalForPath:(NSString *)path
{
  return nil;
}
- (BOOL)renamePath:(NSString *)path toName:(NSString *)name error:(NSString **)error
{
  return YES;
}
- (NSString *)undoTitle
{
  return @"Undo";
}
- (NSString *)redoTitle
{
  return @"Redo";
}
- (BOOL)canUndo
{
  return NO;
}
- (BOOL)canRedo
{
  return NO;
}
- (void)undo
{
}
- (void)redo
{
}
- (oneway void)trashExternalPaths:(NSArray *)paths alreadyConfirmed:(BOOL)confirmed
{
}
- (void)startRequestService
{
}
- (void)afterOperation:(GWOperation *)operation perform:(void (^)(void))block
{
}
- (NSArray *)protocolDescriptions
{
  return @[];
}
- (BOOL)isIdle
{
  return YES;
}
+ (BOOL)setLabel:(GWLabel)label ofPath:(NSString *)path
{
  return YES;
}
+ (BOOL)compressPaths:(NSArray *)paths
{
  return YES;
}
+ (void)extractPaths:(NSArray *)paths
{
}

- (BOOL)transferPaths:(NSArray *)paths
             toFolder:(NSString *)folder
            operation:(NSDragOperation)operation
                error:(NSString **)error
{
  return YES;
}

/* The engine's own delegate methods are not part of this test. */
- (void)operation:(GWOperation *)operation confirmWithReply:(void (^)(BOOL))reply
{
  reply(NO);
}

- (void)operation:(GWOperation *)operation
    resolveConflict:(GWOperationConflict *)conflict
              reply:(void (^)(GWConflictChoice, BOOL))reply
{
  reply(GWConflictChoiceStop, NO);
}
@end

NSString *const GWSystemPaneDock = @"Dock";

@implementation GWSystemPreferences
+ (BOOL)offersPane:(NSString *)pane
{
  return YES;
}

+ (void)showPane:(NSString *)pane
{
}
@end
