/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The emblem a drag of items shows beside the picture of the items, for the
 * operation the drop would run (Mac OS X 10.5): a green plus for a copy, an
 * alias arrow for a link or alias, nothing for a move or a refused drop.  It
 * is a window of its own, so the picture of the items stays as it is. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

typedef enum {
  GWDragEmblemNone = 0,
  GWDragEmblemCopy,
  GWDragEmblemAlias
} GWDragEmblemKind;

/* Asked while the emblem shows, so the operation follows keys pressed with
 * the pointer still. */
typedef void (^GWDragEmblemRefresh)(void);

/* The emblem for the operation a drop answers. */
GWDragEmblemKind GWDragEmblemForOperation(NSDragOperation operation);

@interface GWDragEmblem : NSObject

/* Shows the emblem for operation just below and to the right of the pointer
 * at point (in screen coordinates), or hides it when there is none. */
+ (void)showOperation:(NSDragOperation)operation
        atScreenPoint:(NSPoint)point
              refresh:(GWDragEmblemRefresh)refresh;

/* Hides the emblem; a drag calls this when it leaves a view or ends. */
+ (void)hide;

@end
