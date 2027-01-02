#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# gw-diskarb, NextBSD's way to unmount, eject and watch disks (S-PLAT-615).
# ../GNUmakefile builds it only where the system has Disk Arbitration.

include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

CTOOL_NAME = gw-diskarb
gw-diskarb_C_FILES = main.c GWDiskRequest.c GWDiskWatch.c GWDiskPool.c

# The system's own headers and libraries only: GNUstep and the ports have a
# CoreFoundation and a libdispatch of their own.
CPPFLAGS =
ADDITIONAL_INCLUDE_DIRS = -I/usr/include
ADDITIONAL_CFLAGS = -Wall -fblocks -nostdlibinc -pthread
gw-diskarb_TOOL_LIBS = -L/usr/lib/system -lDiskArbitration -lCoreFoundation \
  -lsystem_dispatch -lsystem_blocks -lpthread

include $(GNUSTEP_MAKEFILES)/ctool.make
