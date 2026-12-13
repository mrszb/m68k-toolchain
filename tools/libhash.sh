#!/bin/sh
# Hash every installed static library with debug info stripped, so two
# toolchain builds can be compared.
# usage: libhash.sh <toolchain-root>     (run the same way native and in Docker)
set -e
export LC_ALL=C                       # same sort order everywhere
cd "$1"
tmp=$(mktemp -d)
find . -name '*.a' | sort | while read -r a; do
    # copy without debug sections; -D zeroes timestamps/uids in the archive
    m68k-elf-objcopy --strip-debug -D "$a" "$tmp/x.a"
    echo "$(sha256sum < "$tmp/x.a" | cut -c1-16)  $a"
done
rm -rf "$tmp"
