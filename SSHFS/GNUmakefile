#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2027 Simon Peter
#
# Builds and installs sshfs, which Filer mounts SFTP servers with, from the
# git submodule beside this file.  Objects go to obj/ so that the submodule
# stays as cloned.

PACKAGE_VERSION := 3.7.7
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

BINDIR ?= $(GNUSTEP_TOOLS)
SBINDIR ?= $(BINDIR)
MANDIR ?= $(GNUSTEP_DOC_MAN)/man1

CC ?= cc
PKG_CONFIG ?= pkg-config
INSTALL ?= install

UNAME_S := $(shell uname -s)

CPPFLAGS += -D_REENTRANT -DHAVE_CONFIG_H -DFUSE_USE_VERSION=31
CFLAGS ?= -O2 -g
CFLAGS += -Wall -Wextra -Wno-sign-compare -Wmissing-declarations -Wwrite-strings -MMD -MP
LDFLAGS ?=

SRC := sshfs
OUT := obj

PKG_MODULES := fuse3 glib-2.0 gthread-2.0
# Recursive, so that "clean" does not ask for libraries.
CPPFLAGS += -I$(OUT) $(shell $(PKG_CONFIG) --cflags $(PKG_MODULES))
LDLIBS += $(shell $(PKG_CONFIG) --libs $(PKG_MODULES))

SOURCES := $(SRC)/sshfs.c $(SRC)/cache.c
IDMAP_DEFAULT := none

ifeq ($(UNAME_S),Darwin)
CPPFLAGS += -DFUSE_DARWIN_ENABLE_EXTENSIONS=0 -I$(SRC)/compat
SOURCES += $(SRC)/compat/darwin_compat.c
IDMAP_DEFAULT := user
endif

OBJS := $(SOURCES:$(SRC)/%.c=$(OUT)/%.o)

RST2MAN := $(shell command -v rst2man 2>/dev/null || command -v rst2man.py 2>/dev/null || \
	(python3 -c 'import docutils.core' 2>/dev/null && echo 'python3 -m docutils --writer=manpage'))
ifneq ($(RST2MAN),)
MANPAGE := $(OUT)/sshfs.1
endif

.PHONY: all clean distclean check install uninstall

all: $(OUT)/sshfs $(MANPAGE)

$(SRC)/sshfs.c:
	git submodule update --init --depth 1 $(SRC)

$(SRC)/cache.c $(SRC)/sshfs.rst $(SRC)/test/test_cache.c: $(SRC)/sshfs.c

$(OUT)/sshfs: $(OBJS)
	$(CC) $(LDFLAGS) -o $@ $(OBJS) $(LDLIBS)

$(OUT)/%.o: $(SRC)/%.c $(OUT)/config.h
	@mkdir -p $(@D)
	$(CC) $(CPPFLAGS) $(CFLAGS) -c -o $@ $<

$(OUT)/config.h: GNUmakefile
	@mkdir -p $(@D)
	@printf '#define PACKAGE_VERSION "%s"\n#define IDMAP_DEFAULT "%s"\n' \
		'$(PACKAGE_VERSION)' '$(IDMAP_DEFAULT)' > $@

ifneq ($(RST2MAN),)
$(MANPAGE): $(SRC)/sshfs.rst
	@mkdir -p $(@D)
	$(RST2MAN) $< $@
endif

$(OUT)/test_cache: $(SRC)/test/test_cache.c $(SRC)/cache.c $(OUT)/config.h
	$(CC) $(CPPFLAGS) -I$(SRC) $(CFLAGS) $(LDFLAGS) -o $@ $(SRC)/test/test_cache.c $(LDLIBS)

check: $(OUT)/test_cache
	./$(OUT)/test_cache

install: all
	$(INSTALL) -d $(BINDIR) $(SBINDIR)
	$(INSTALL) -m 755 $(OUT)/sshfs $(BINDIR)/sshfs
	@set -e; \
	from=$$(cd -P -- "$(SBINDIR)" && pwd -P); \
	to=$$(cd -P -- "$(BINDIR)" && pwd -P); \
	if [ "$$from" = "$$to" ]; then \
		target=sshfs; \
	else \
		common="$$from"; up=""; \
		while [ "$${to#$$common/}" = "$$to" ]; do \
			common=$${common%/*}; up="../$$up"; \
		done; \
		target="$${up}$${to#$$common/}/sshfs"; \
	fi; \
	for name in mount.sshfs mount.fuse.sshfs; do \
		ln -sf -- "$$target" "$(SBINDIR)/$$name"; \
	done
ifneq ($(MANPAGE),)
	$(INSTALL) -d $(MANDIR)
	$(INSTALL) -m 644 $(MANPAGE) $(MANDIR)/sshfs.1
endif

uninstall:
	rm -f $(BINDIR)/sshfs \
		$(SBINDIR)/mount.sshfs \
		$(SBINDIR)/mount.fuse.sshfs \
		$(MANDIR)/sshfs.1

clean distclean:
	rm -rf $(OUT)

-include $(OBJS:.o=.d)
