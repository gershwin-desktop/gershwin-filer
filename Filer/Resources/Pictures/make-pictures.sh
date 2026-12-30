#!/bin/sh
#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Renders the pictures of volumes, the Network place, the eject target of
# the Dock and smart folders from the SVG files beside this script into the
# folder above.  Run it after a change of an SVG file and commit the result;
# the build does not need it.  Needs rsvg-convert, png2icns and ImageMagick.
set -e
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

render() {
  rsvg-convert -w "$2" -h "$2" -o "$work/$1-$2.png" "$1.svg"
}

for name in CD Eject Network; do
  for side in 16 32 48 128; do
    render "$name" "$side"
  done
  png2icns "../$name.icns" "$work/$name-16.png" "$work/$name-32.png" \
    "$work/$name-48.png" "$work/$name-128.png"
done

# The first page gives the picture its size, the others serve larger icons.
for side in 48 128 256; do
  render SmartFolder "$side"
done
convert "$work/SmartFolder-48.png" "$work/SmartFolder-128.png" "$work/SmartFolder-256.png" \
  -strip -compress lzw ../SmartFolder.tiff
