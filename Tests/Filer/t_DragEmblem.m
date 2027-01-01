/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which emblem a drag shows for the operation a drop would run (S-CORE-086):
 * a plus for a copy, an alias arrow for an alias or link, none for a move. */

#include "GWDragEmblem.m"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-CORE-086 the emblem names the operation of the drop")
  PASS(GWDragEmblemForOperation(NSDragOperationCopy) == GWDragEmblemCopy,
       "a copy shows the plus");
  PASS(GWDragEmblemForOperation(NSDragOperationLink | NSDragOperationGeneric) == GWDragEmblemAlias,
       "an alias shows the alias arrow");
  PASS(GWDragEmblemForOperation(NSDragOperationLink) == GWDragEmblemAlias,
       "a link shows the alias arrow");
  PASS(GWDragEmblemForOperation(NSDragOperationMove) == GWDragEmblemNone,
       "a move shows no emblem, as in Mac OS X 10.5");
  PASS(GWDragEmblemForOperation(NSDragOperationNone) == GWDragEmblemNone,
       "a refused drop shows no emblem");
  END_SET("S-CORE-086 the emblem names the operation of the drop")

  [pool release];
  return 0;
}
