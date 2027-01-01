#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2027 Simon Peter
#
# Builds and installs sshfs, which Filer mounts SFTP servers with, from the
# git submodule beside this file.  sshfs uses GLib, which we do not, so a
# copy in obj/ is patched to use util.c instead; the submodule stays as cloned.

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
# The warnings sshfs itself builds with; -Wextra flags what it leaves unused
# on systems without vsock.
CFLAGS += -Wall -Wno-sign-compare -Wmissing-declarations -Wwrite-strings -MMD -MP
LDFLAGS ?=

SRC := sshfs
OUT := obj
SRCCOPY := $(OUT)/src
PATCH := patches/no-glib.patch

PKG_MODULES := fuse3
# Recursive, so that "clean" does not ask for libraries.
CPPFLAGS += -I$(OUT) -I. -pthread $(shell $(PKG_CONFIG) --cflags $(PKG_MODULES))
LDLIBS += -pthread $(shell $(PKG_CONFIG) --libs $(PKG_MODULES))

SOURCES := $(SRCCOPY)/sshfs.c $(SRCCOPY)/cache.c util.c
IDMAP_DEFAULT := none

ifeq ($(UNAME_S),Darwin)
CPPFLAGS += -DFUSE_DARWIN_ENABLE_EXTENSIONS=0 -I$(SRC)/compat
SOURCES += $(SRCCOPY)/compat/darwin_compat.c
IDMAP_DEFAULT := user
endif

OBJS := $(patsubst %.c,$(OUT)/%.o,$(patsubst $(SRCCOPY)/%,%,$(SOURCES)))

RST2MAN := $(shell command -v rst2man 2>/dev/null || command -v rst2man.py 2>/dev/null || \
	(python3 -c 'import docutils.core' 2>/dev/null && echo 'python3 -m docutils --writer=manpage'))
ifneq ($(RST2MAN),)
MANPAGE := $(OUT)/sshfs.1
endif

.PHONY: all clean distclean check install uninstall

all: $(OUT)/sshfs $(MANPAGE)

$(SRC)/sshfs.c:
	git submodule update --init --depth 1 $(SRC)

$(SRC)/sshfs.rst: $(SRC)/sshfs.c

$(SRCCOPY)/.patched: $(SRC)/sshfs.c $(PATCH)
	rm -rf $(SRCCOPY)
	@mkdir -p $(SRCCOPY)
	cd $(SRC) && cp -R sshfs.c cache.c cache.h compat test $(CURDIR)/$(SRCCOPY)
	patch -s -p1 -d $(SRCCOPY) < $(PATCH)
	@touch $@

$(SRCCOPY)/sshfs.c $(SRCCOPY)/cache.c $(SRCCOPY)/compat/darwin_compat.c \
$(SRCCOPY)/test/test_cache.c: $(SRCCOPY)/.patched

$(OUT)/sshfs: $(OBJS)
	$(CC) $(LDFLAGS) -o $@ $(OBJS) $(LDLIBS)

$(OUT)/util.o: util.c util.h
	@mkdir -p $(@D)
	$(CC) $(CPPFLAGS) $(CFLAGS) -c -o $@ $<

$(OUT)/%.o: $(SRCCOPY)/%.c $(SRCCOPY)/.patched $(OUT)/config.h util.h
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

$(OUT)/test_cache: $(SRCCOPY)/test/test_cache.c $(SRCCOPY)/cache.c $(OUT)/util.o $(OUT)/config.h
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LDFLAGS) -o $@ $(SRCCOPY)/test/test_cache.c $(OUT)/util.o $(LDLIBS)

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
