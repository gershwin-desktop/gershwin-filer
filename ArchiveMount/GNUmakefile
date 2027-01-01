#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2027 Simon Peter
#
# Builds and installs archivemount, which Filer mounts archives with, from the
# git submodule beside this file.  Its own makefile runs in obj/ so that the
# submodule stays as cloned.

include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

INSTALL ?= install
SRC := archivemount-ng
OUT := obj

# What its makefile would ask git for.  Written down here because git refuses
# to answer in a checkout another user owns; bump both with the submodule.
VERSION := 8e8d7da
SOURCE_DATE := 1790588894

.PHONY: all clean distclean check install uninstall

all: $(SRC)/Makefile
	@mkdir -p $(OUT)
	$(MAKE) -C $(OUT) --no-print-directory -f $(CURDIR)/$(SRC)/Makefile \
		VPATH=$(CURDIR)/$(SRC) FUSES=fuse3 VERSION=$(VERSION) \
		SOURCE_DATE_EPOCH=$(SOURCE_DATE) archivemount archivemount.1

$(SRC)/Makefile:
	git submodule update --init --depth 1 $(SRC)

install: all
	$(INSTALL) -d $(GNUSTEP_TOOLS) $(GNUSTEP_DOC_MAN)/man1
	$(INSTALL) -m 755 $(OUT)/archivemount $(GNUSTEP_TOOLS)/archivemount
	$(INSTALL) -m 644 $(OUT)/archivemount.1 $(GNUSTEP_DOC_MAN)/man1/archivemount.1

uninstall:
	rm -f $(GNUSTEP_TOOLS)/archivemount $(GNUSTEP_DOC_MAN)/man1/archivemount.1

clean distclean:
	rm -rf $(OUT)
