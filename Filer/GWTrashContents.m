/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWTrashContents.h"
#import "GWSidebar.h"

@interface GWTrashContents () <GWFolderModelObserver>
@end

@implementation GWTrashContents {
  GWTrashSet *_trashSet;
  void (^_changed)(void);
  NSMutableArray *_models; /* one per other disk with a Trash */
  NSArray *_items;         /* what was made last, and of what */
  NSArray *_homeItems;
  GWSortKey _sortKey;
  BOOL _ascending;
}

- (instancetype)initWithTrashSet:(GWTrashSet *)trashSet changed:(void (^)(void))changed
{
  self = [super init];
  if (self != nil) {
    _trashSet = trashSet;
    _changed = [changed copy];
    _models = [NSMutableArray array];
    /* A disk came or went, or something was thrown away on a disk for the
     * first time. */
    for (NSString *notice in
         @[ GWSidebarVolumesDidChangeNotification, GWFileSystemDidChangeNotification ]) {
      [[NSNotificationCenter defaultCenter] addObserver:self
                                               selector:@selector(findTrashes)
                                                   name:notice
                                                 object:nil];
    }
    [self findTrashes];
  }
  return self;
}

- (void)close
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  _changed = nil;
  for (GWFolderModel *model in _models) {
    [model removeObserver:self];
  }
  [_models removeAllObjects];
  _items = nil;
  _homeItems = nil;
}

- (void)findTrashes
{
  NSMutableArray *paths = [NSMutableArray array];
  GWTrashSet *trashSet = _trashSet;
  __weak GWTrashContents *weakSelf = self;
  GWDetach(
      ^{
        for (GWTrash *trash in [trashSet trashes]) {
          if (trash != trashSet.home) {
            [paths addObject:trash.path];
          }
        }
      },
      ^{
        [weakSelf showTrashesAt:paths];
      });
}

- (void)showTrashesAt:(NSArray *)paths
{
  if (_changed == nil || [[_models valueForKey:@"path"] isEqual:paths]) {
    return;
  }
  NSMutableArray *models = [NSMutableArray array];
  for (NSString *path in paths) {
    GWFolderModel *model = [GWFolderModel modelShownForPath:path];
    if (![_models containsObject:model]) {
      [model addObserver:self];
    }
    [models addObject:model];
  }
  for (GWFolderModel *model in _models) {
    if (![models containsObject:model]) {
      [model removeObserver:self];
    }
  }
  _models = models;
  [self othersChanged];
}

- (void)othersChanged
{
  _homeItems = nil;
  if (_changed != nil) {
    _changed();
  }
}

- (NSArray *)itemsWithModel:(GWFolderModel *)model
{
  NSArray *homeItems = model.items ?: @[];
  if (_items != nil && _homeItems == homeItems && _sortKey == model.sortKey &&
      _ascending == model.ascending) {
    return _items;
  }
  NSMutableArray *items = [NSMutableArray array];
  for (GWFolderModel *other in _models) {
    [items addObjectsFromArray:other.items ?: @[]];
  }
  _homeItems = homeItems;
  _sortKey = model.sortKey;
  _ascending = model.ascending;
  _items = [items count] == 0 ? homeItems
                              : GWSortedItems([homeItems arrayByAddingObjectsFromArray:items],
                                              _sortKey, _ascending);
  return _items;
}

- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  /* Only the look of items changed: they are drawn from the same objects. */
  if (change != nil && change.previousItems == nil) {
    if (_changed != nil) {
      _changed();
    }
    return;
  }
  [self othersChanged];
}

- (void)folderModelDidVanish:(GWFolderModel *)model
{
  [model removeObserver:self];
  [_models removeObject:model];
  [self othersChanged];
}

@end
