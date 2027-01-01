#!/bin/sh
#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Fails when the repository holds something that is not permissively
# licensed, as far as a program can tell:
#
#   - a source or build file without an SPDX line that says BSD-2-Clause
#     (alone, or with MIT for the parts THIRD-PARTY-LICENSES.md lists);
#   - any file that names a copyleft license as its own;
#   - an include of a framework of the earlier Workspace application, whose
#     code is under the GPL;
#   - a folder of that application.
#
# Run from anywhere: sh Tools/license-guard.sh

cd "$(dirname "$0")/.." || exit 2
found=$(mktemp) || exit 2
trap 'rm -f "$found"' EXIT

# Build output is skipped, as is sshfs (a program of its own, cloned and
# built, not part of Filer), and so is the makefile gnustep-tests writes into
# every suite (the one next to a TestInfo marker).
files() {
  find . \( -name .git -o -name obj -o -name derived_src -o -name '*.framework' \
    -o -name '*.app' -o -name '*.gwext' -o -path ./Tests/Fixtures/interop \
    -o -path ./SSHFS/sshfs -o -path ./SSHFS/patches \
    -o -path ./ArchiveMount/archivemount-ng \) -prune \
    -o -type f "$@" -print | sort |
    while IFS= read -r f; do
      case $f in */GNUmakefile) [ -e "$(dirname "$f")/TestInfo" ] && continue ;; esac
      printf '%s\n' "$f"
    done
}

files \( -name '*.m' -o -name '*.h' -o -name '*.c' -o -name 'GNUmakefile*' -o -name '*.make' \
  -o -name '*.sh' -o -name '*.py' -o -name '*.plist' -o -name '*.yml' \) |
  while IFS= read -r f; do
    head -n 12 "$f" |
      grep -qE 'SPDX-License-Identifier: BSD-2-Clause( AND MIT)?( \*/)?$' ||
      echo "$f: no SPDX line that says BSD-2-Clause"
  done >>"$found"

# The words are put together here so that this file does not hold them.
g='GP''L'
copyleft="SPDX-License-Identifier:.*$g|GNU (Lesser |Library |Affero )?General Public|under the (terms of the )?(GNU )?L?$g"
files ! -name README.md ! -name AGENTS.md ! -name license-guard.sh |
  while IFS= read -r f; do
    grep -qIE "$copyleft" "$f" && echo "$f: names a copyleft license"
  done >>"$found"

files \( -name '*.m' -o -name '*.h' -o -name '*.c' \) |
  while IFS= read -r f; do
    grep -nE '^[[:space:]]*#[[:space:]]*(import|include)[[:space:]]*[<"](FSNode|Operation|Inspector|DBKit|GWMetadata|GSMetadata|DSStore)/' "$f" |
      sed "s;^;$f: ;"
  done >>"$found"

for d in Workspace FSNode Operation Inspector DBKit GWMetadata DSStore; do
  [ -e "$d" ] && echo "$d: a folder of the earlier application"
done >>"$found"

if [ -s "$found" ]; then
  cat "$found"
  echo "license guard: $(wc -l <"$found" | tr -d ' ') problems"
  exit 1
fi
echo "license guard: everything is permissively licensed"
