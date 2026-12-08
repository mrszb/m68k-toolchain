#!/usr/bin/env bash
# manual-build-order.sh — REFERENCE ONLY
#
# The m68k-elf toolchain is built with crosstool-NG (m68k_cross_on_debian.sh
# or the Dockerfile). This file shows what crosstool-NG does underneath, as a
# plain sequence of configure/make steps, condensed from the old hand-written
# virt/build_cross.sh (GCC 11.2, removed; see tag legacy-gcc11-vagrant).
#
# It should work, but it is not maintained or tested. Differences from crosstool-NG:
# no patches, no checksum checks, and no strip or read-only install.
#
# Why this order: a full GCC for a bare-metal target needs the C library
# (newlib), and newlib needs a compiler. So:
#   1. binutils        assembler, linker, objcopy ...
#   2. core gcc        C-only, no libc headers: just enough to build newlib
#   3. newlib          C library + libgloss (startup/syscall stubs)
#   4. final gcc       C/C++ against newlib, plus libstdc++
#   5. gdb             debugger (host tool, independent of the rest)

set -euo pipefail

TARGET=m68k-elf
PREFIX=$HOME/x-tools/manual-$TARGET
CPU=cpu32                      # default -mcpu, same as CT_ARCH_CPU

BINUTILS=2.47
GCC=16.2.0
NEWLIB=4.6.0.20260123
GDB=17.2

JOBS=$(nproc)
export PATH=$PREFIX/bin:$PATH
mkdir -p src build && cd src

# --- sources ---------------------------------------------------------------
wget -nc https://ftp.gnu.org/gnu/binutils/binutils-$BINUTILS.tar.xz
wget -nc https://ftp.gnu.org/gnu/gcc/gcc-$GCC/gcc-$GCC.tar.xz
wget -nc https://sourceware.org/pub/newlib/newlib-$NEWLIB.tar.gz
wget -nc https://ftp.gnu.org/gnu/gdb/gdb-$GDB.tar.xz
for f in *.tar.*; do tar xf "$f"; done

# gmp/mpfr/mpc/isl built in-tree with gcc. The old script used the distro's
# -dev packages, which tied the toolchain to that distro's shared libraries;
# crosstool-NG builds them statically too.
(cd gcc-$GCC && ./contrib/download_prerequisites)
cd ../build

# --- 1. binutils -----------------------------------------------------------
mkdir -p binutils && cd binutils
../../src/binutils-$BINUTILS/configure --target=$TARGET --prefix=$PREFIX \
    --disable-nls --disable-werror
make -j$JOBS && make install
cd ..

# --- 2. core gcc (C only, no libc yet) -------------------------------------
mkdir -p gcc-core && cd gcc-core
../../src/gcc-$GCC/configure --target=$TARGET --prefix=$PREFIX \
    --with-cpu=$CPU --enable-languages=c --without-headers --with-newlib \
    --disable-nls --disable-shared --disable-threads --disable-libssp
make -j$JOBS all-gcc all-target-libgcc
make install-gcc install-target-libgcc
cd ..

# --- 3. newlib -------------------------------------------------------------
# The old script passed --disable-libgloss; here libgloss is built, as in crosstool-NG.
mkdir -p newlib && cd newlib
../../src/newlib-$NEWLIB/configure --target=$TARGET --prefix=$PREFIX
make -j$JOBS && make install
cd ..

# --- 4. final gcc (C, C++, libstdc++) --------------------------------------
mkdir -p gcc-final && cd gcc-final
../../src/gcc-$GCC/configure --target=$TARGET --prefix=$PREFIX \
    --with-cpu=$CPU --enable-languages=c,c++ --with-newlib \
    --disable-nls --disable-shared --disable-threads --disable-libssp
make -j$JOBS && make install
cd ..

# --- 5. gdb (needs libgmp-dev and libmpfr-dev on the host) -----------------
mkdir -p gdb && cd gdb
../../src/gdb-$GDB/configure --target=$TARGET --prefix=$PREFIX --disable-nls
make -j$JOBS && make install
cd ..

$PREFIX/bin/$TARGET-gcc --version
