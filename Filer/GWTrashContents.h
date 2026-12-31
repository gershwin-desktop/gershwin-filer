/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the Trash window shows (S-OPS-413): the items of the home folder's
 * Trash, which the window reads as any folder, and those in the Trashes of
 * the other disks, which come and go with the disks. */

#import <GWCore/GWCore.h>

@interface GWTrashContents : NSObject

/* changed is called on the main thread when the items of another disk
 * changed. */
- (instancetype)initWithTrashSet:(GWTrashSet *)trashSet changed:(void (^)(void))changed;

/* The items of model and of the other disks in the order model keeps: its
 * own array while the other disks have none, and the same array again as
 * long as nothing changed. */
- (NSArray *)itemsWithModel:(GWFolderModel *)model;

/* The window closed or shows another folder. */
- (void)close;

@end
