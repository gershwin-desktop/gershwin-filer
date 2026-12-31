/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* One Trash folder and where its items came from (S-OPS-401 to S-OPS-406).
 * Origins live in the Trash folder's own .DS_Store as the ptbN (original
 * name) and ptbL (original folder, from the root, or from the top of the
 * disk whose Trash it is, without the leading slash and ending in a slash)
 * records, keyed by the name in the Trash, so a put
 * back works after a restart and other tools that read the store agree. */

#import <Foundation/Foundation.h>

/* The folder at the top of a disk that holds one Trash per user. */
extern NSString *const GWDiskTrashesName;

/* Whether a disk's Trash can take items (S-OPS-411). */
typedef NS_ENUM(NSInteger, GWTrashStanding) {
  GWTrashReady,              /* it is there, or the user may make it */
  GWTrashNeedsAdministrator, /* only the administrator may make or change it */
  GWTrashUnusable            /* something else has its place */
};

@interface GWTrash : NSObject

/* The user's Trash, ~/.Trash. */
+ (instancetype)defaultTrash;

/* A Trash at another folder; tests use a temporary one. */
- (instancetype)initWithPath:(NSString *)path;

/* The Trash the disk mounted at disk keeps for the current user, or for
 * user (S-OPS-411): .Trashes/<user number> at its top. */
+ (instancetype)trashOfDisk:(NSString *)disk;
+ (instancetype)trashOfDisk:(NSString *)disk user:(unsigned int)user;

@property (nonatomic, readonly, copy) NSString *path;
/* The top of the disk whose Trash this is; nil for the home folder's. */
@property (nonatomic, readonly, copy) NSString *disk;
/* Whether it can take items; asks the disk. */
@property (nonatomic, readonly) GWTrashStanding standing;
/* The folder is there. */
@property (nonatomic, readonly) BOOL exists;

/* The origins are read but never written: the administrator side
 * leaves the store to the user's side, so it never becomes root's file. */
@property (nonatomic) BOOL keepsOriginsUnchanged;

/* Makes the folder if it is missing.  On a disk it is private to its user,
 * also when the administrator makes it, and never reached through a link
 * somebody else put there. */
- (BOOL)ensureExists:(NSError **)error;

/* YES when path is the Trash folder or inside it. */
- (BOOL)containsPath:(NSString *)path;

/* Why the item at path cannot be renamed, or nil: nothing in the Trash can
 * be (S-CORE-079). */
- (NSString *)renameRefusalForPath:(NSString *)path;

/* name, or its copy name when name is taken in the Trash (S-OPS-402). */
- (NSString *)freeNameForName:(NSString *)name;

/* The entries the user sees: the store and sidecars do not count
 * (S-OPS-406). */
- (NSArray *)visibleNames;
- (BOOL)isEmpty;

/* Where the item called name in the Trash came from, or nil.  A disk can
 * come from anywhere, so an origin outside the disk is none. */
- (NSString *)originalPathForName:(NSString *)name;

/* Adds origins (trash name -> original full path) and drops the records of
 * items no longer in the Trash.  A store that exists but cannot be read is
 * left untouched and NO is returned (S-OPS-403). */
- (BOOL)recordOrigins:(NSDictionary *)originalPathsByName;

/* Drops records of items no longer in the Trash. */
- (BOOL)pruneOrigins;

/* Put Back is possible for every name: origin known, the original folder
 * exists and is a folder, nothing at the original path (S-OPS-404). */
- (BOOL)canPutBackNames:(NSArray *)names;

@end
