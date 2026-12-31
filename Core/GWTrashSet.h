/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Trash as the user knows it (S-OPS-410 to S-OPS-413): one place, made
 * of the home folder's Trash and of one on each other disk, so that an item
 * thrown away is only renamed and never copied to another disk.
 *
 * Every question but -containsPath: and -home looks at disks, which can be
 * slow: the main thread asks within a limit (GWAskWithin.h). */

#import "GWTrash.h"
#import <Foundation/Foundation.h>

/* A mounted file system, as whoever knows the mount table tells it. */
@interface GWTrashDisk : NSObject

/* keepsTrash: NO for a network share and for what is no disk at all, where
 * items are deleted at once. */
+ (instancetype)diskAtPath:(NSString *)path keepsTrash:(BOOL)keepsTrash;

@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic, readonly) BOOL keepsTrash;

@end

@interface GWTrashSet : NSObject

/* Tells the mounted file systems, an array of GWTrashDisk, on any thread.
 * Set once at start, by the application, as the core knows no mounts. */
+ (void)setDiskLister:(NSArray * (^)(void))lister;

/* The user's: ~/.Trash and the Trash of each disk of the lister. */
+ (instancetype)defaultSet;

/* disks nil: home takes everything, wherever it comes from. */
- (instancetype)initWithTrash:(GWTrash *)home disks:(NSArray * (^)(void))disks;

/* The home folder's Trash, whose window shows them all. */
@property (nonatomic, readonly, strong) GWTrash *home;

/* The Trash on the disk of folder, which need not exist yet; nil when that
 * disk keeps none. */
- (GWTrash *)trashForItemsInFolder:(NSString *)folder;

/* The Trash that path is, or is inside of; nil when it is in none. */
- (GWTrash *)trashContainingPath:(NSString *)path;

/* Those that exist, the home folder's first. */
- (NSArray *)trashes;

/* Nothing the user can see in any of them (S-OPS-406). */
- (BOOL)isEmpty;

/* The same for a menu or a picture, which cannot wait for a disk: what was
 * last known of the disks when they do not answer at once. */
- (BOOL)looksEmpty;

@end
