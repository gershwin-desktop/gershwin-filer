#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Included after common.make.  gnustep-make's config.make puts the System
# headers into CPPFLAGS, which comes before every include directory of the
# project, so an installed (older) GWCore or GWPlatform would shadow the
# headers of the tree being built.  The System headers stay searched: the
# domain list adds them again after the project's own directories.

CPPFLAGS := $(filter-out -I$(GNUSTEP_SYSTEM_HEADERS),$(CPPFLAGS))

# The tree's frameworks are named by their framework names (<GWCore/...>,
# <GWPlatform/...>, <GWCoreServices/...>), in the sources, the tests and the
# frameworks' own public headers.  In a tree that has not been installed
# (CI builds and tests before any install), those names exist only as the
# links each framework build makes in its derived_src; the frameworks are
# built in the order CoreServices, Core, Platform.
LOCAL_HEADERS_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
ADDITIONAL_INCLUDE_DIRS += -I$(LOCAL_HEADERS_ROOT)/CoreServices/derived_src \
  -I$(LOCAL_HEADERS_ROOT)/Core/derived_src -I$(LOCAL_HEADERS_ROOT)/Platform/derived_src

# GWLocalization.h, the one way the code names a string the user reads
# (S-SHELL-400), is private to the tree and shared by every part of it.
ADDITIONAL_INCLUDE_DIRS += -I$(LOCAL_HEADERS_ROOT)/Localization

# Where the built frameworks keep their libraries; frameworks have no
# versions on Windows.
ifeq ($(GNUSTEP_TARGET_OS),mingw32)
FRAMEWORK_LIBRARIES =
else
FRAMEWORK_LIBRARIES = /Versions/1
endif
CORESERVICES_DIR = $(LOCAL_HEADERS_ROOT)/CoreServices/GWCoreServices.framework$(FRAMEWORK_LIBRARIES)
CORE_DIR = $(LOCAL_HEADERS_ROOT)/Core/GWCore.framework$(FRAMEWORK_LIBRARIES)
PLATFORM_DIR = $(LOCAL_HEADERS_ROOT)/Platform/GWPlatform.framework$(FRAMEWORK_LIBRARIES)

# Windows lacks the Unix calls Filer is written with; this header, included
# before every source, declares them for it.
ifeq ($(GNUSTEP_TARGET_OS),mingw32)
WINDOWS_HEADERS := $(LOCAL_HEADERS_ROOT)/CoreServices/Windows
ADDITIONAL_CPPFLAGS += -include $(WINDOWS_HEADERS)/GWPosix.h
ADDITIONAL_INCLUDE_DIRS += -I$(WINDOWS_HEADERS) -I$(WINDOWS_HEADERS)/include
endif
