#!/bin/sh
# Per-member comparison of one archive: hash of each object (debug stripped),
# plus how many build-path strings it contains.
# usage: libmembers.sh <archive>
set -e
export LC_ALL=C                       # same sort order everywhere
tmp=$(mktemp -d)
cd "$tmp"
m68k-elf-ar x "$1"
for o in $(m68k-elf-ar t "$1" | sort); do
    m68k-elf-objcopy --strip-debug "$o" s.o
    # grep -a reads the binary as text; no need for 'strings' (absent in Docker)
    paths=$(grep -a -c -E '/home/|/build/' s.o || true)
    echo "$(sha256sum < s.o | cut -c1-16) paths=$paths  $o"
done
cd /; rm -rf "$tmp"