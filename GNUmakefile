#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Filer, the file manager of the Gershwin desktop: the desktop, the Dock and
# the folder windows.  "make" builds everything, "make install" installs it
# into the SYSTEM domain.
#
# eject and umount (Tools) have the names of the system's commands because
# they stand in for them (S-DESK-043); wopen and dsutil keep the names
# scripts know (S-PLAT-734).

PACKAGE_NAME = filer
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

SUBPROJECTS = CoreServices Core Platform Filer Extensions
# The command line unmount tools wrap programs Windows does not have.
ifneq ($(GNUSTEP_TARGET_OS),mingw32)
SUBPROJECTS += Tools
endif
# These need libfuse 3, which the systems left out do not have.  NextBSD is
# freebsd to gnustep-make, so only its kernel name tells it apart.
ifeq ($(filter mingw32 openbsd% netbsd%,$(GNUSTEP_TARGET_OS))$(filter NextBSD,$(shell uname -s)),)
SUBPROJECTS += SSHFS ArchiveMount
endif

include $(GNUSTEP_MAKEFILES)/aggregate.make

# "make update-strings" brings the Localizable.strings of every part up
# to date with the keys the sources name (S-SHELL-400).  gnustep-make's own
# "make strings" knows only the toolkit's macro names.
update-strings:
	sh Localization/update-strings.sh

.PHONY: update-strings
