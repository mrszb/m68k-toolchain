# syntax=docker/dockerfile:1
#
# Bare-metal m68k-elf cross-toolchain for CPU32.
# Host architecture: x86-64 Linux (linux/amd64).
#
# Build with --target runtime (default), emulator, test or explorer.
# See README.md for tags and examples.

# Build a Linux-hosted cross compiler for bare-metal Motorola CPU32 firmware.
# The supported host is linux/amd64. FROM follows the selected Docker platform,
# so on another architecture select --platform=linux/amd64 and provide a builder
# that can execute amd64 binaries. This file does not enforce that platform.
# The compiler itself runs on Linux. Its m68k-elf output contains big-endian
# 32-bit target code with no Linux kernel or system loader on the target.
#
# crosstool-NG coordinates source retrieval, patching and staged compilation.
# GCC provides C and C++ front ends and generates instructions. GNU binutils
# assembles and links them and can inspect ELF files or extract raw binaries.
# GCC's libgcc supplies low-level helpers such as wide arithmetic. Newlib
# provides libc and libm and needs platform hooks for services such as I/O.
# GCC's libstdc++ builds on these facilities. Its installed C++23 sources
# support import std and import std.compat after compiling module interfaces.
# Keep -mcpu=cpu32 throughout compilation and linking. Generic 68020 code
# can use instructions such as bit-field operations that CPU32 cannot run.
#
# BuildKit dependency graph (arrows point from input to consumer)
#   debian:trixie-slim (release adjustable)
#     +-- FROM --> crosstool-ng --> build --> support --> test
#     |                               |          |
#     |                         COPY prefix      | COPY runner, checker,
#     |                               |          | BSP and notices
#     |                               v          v
#     +-- FROM -----------------> toolchain --> emulator --> explorer
#                                     |                       ^
#                                     +-------> runtime       | COPY node,
#                                               (default)     | built site
#   node:22-trixie-slim --> explorer-build -------------------+
# Unlabelled edges between stages inherit the parent through FROM.
# COPY edges bring selected files across without inheriting image settings.
#
# Build from the repository root with BuildKit. The final dot supplies the
# context for local COPY sources. .dockerignore starts by excluding everything,
# then admits the shared config, patches, tests and tool scripts, excluding
# tests/build and tests/musashi. This prevents stale host objects or a local
# checkout from satisfying Make prerequisites. Check these patterns first if
# COPY cannot find a new input. A runtime bind mount bypasses this filter.
#
# For all three images, build the compiler first, then add emulator support,
# then run regressions. Use the same builder, platform and arguments so later
# targets can reuse earlier results. Each command also works independently.
#   docker build --target runtime -t m68k-toolchain:runtime .
#   docker build --target emulator -t m68k-toolchain:emulator .
#   docker build --target test -t m68k-toolchain:test .
#   docker build --target explorer -t m68k-toolchain:explorer .
#
# runtime supplies the cross tools and make for a firmware project. Try a
# compile and disassembly without needing a linker script or board libraries.
#   docker run --rm m68k-toolchain:runtime sh -ec '
#     echo "int twice(int x) { return x+x; }" | "$CC" -mcpu=cpu32 -O2 -x c -c -o /tmp/demo.o -
#     m68k-elf-objdump -d /tmp/demo.o
#   '
#
# emulator adds a host runner and a minimal simulated board. A complete
# compile, check and execution example follows near the emulator stage.
#   docker run --rm m68k-toolchain:emulator cpu32_check.py --help
#
# test retains the development environment and reruns the regression suite.
#   docker run --rm m68k-toolchain:test
#
# The first line selects the Dockerfile frontend. Keep it ahead of ordinary
# comments so BuildKit recognizes the directive and parses RUN --mount.
# ARG before the first FROM makes the release available to both base image
# references. Override with --build-arg DEBIAN_RELEASE=... at build time.
# To read this global argument inside a RUN, redeclare ARG in that stage.
# It does not become a container environment variable.
ARG DEBIAN_RELEASE=trixie
# Node.js major version for building and running Compiler Explorer (explorer
# image only). The pinned CE revision states its minimum in .node-version.
ARG NODE_VERSION=22

########################################################################
# crosstool-NG
# FROM starts a filesystem and image configuration from the selected Debian
# release. AS gives later stages a stable name independent of stage numbering.
# Slim keeps the initial package set small. Both host environments start from
# the same release to reduce library ABI differences across the COPY boundary.
FROM debian:${DEBIAN_RELEASE}-slim AS crosstool-ng

# This stage-scoped ARG selects unattended debconf prompts for package setup.
# Descendant stages inherit the argument during builds. A fresh FROM needs
# its own declaration. Avoid ENV here so interactive containers keep their
# normal package configuration behavior.
#
# Shell-form RUN uses /bin/sh -c. Backslashes join physical lines and &&
# stops the chain at the first error. A successful RUN records filesystem
# changes in a layer. Shell state such as cd ends with that RUN. Keeping
# index refresh and install together avoids using a separately cached stale
# index. -y accepts installation and --no-install-recommends limits optional
# packages. Removing indexes before the layer closes saves space. Deleting
# them in a later layer would leave the original bytes in the lower layer.
#
# Explicit build packages grouped by role (some support optional build paths)
#   autoconf generates configure scripts, automake generates Makefile.in,
#   libtool-bin supplies GNU libtool for portable library build rules.
#   bison generates parsers and flex generates scanners for tools that read
#   configuration or source languages. libncurses-dev provides terminal UI
#   headers and libraries for Kconfig tools such as menuconfig.
#   gcc compiles host C programs, g++ builds C++ programs including GCC
#   itself, make schedules recipes and gawk processes text in build scripts.
#   python3-dev provides Python development headers and pulls in Python 3
#   for scripts. help2man converts command help to manual pages and texinfo
#   supplies makeinfo for GNU documentation.
#   git checks out crosstool-NG and later Musashi. wget fetches source
#   archives and ca-certificates provides trust roots for HTTPS clients.
#   bzip2 handles .bz2, xz-utils handles .xz and unzip extracts ZIP files.
#   file identifies file formats, patch applies source diffs and rsync
#   synchronizes directory trees while preserving selected metadata.
# The list covers the whole builder lineage. Removing a tool can surface
# only later when a component configures, generates files or extracts sources.
ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        autoconf automake bison bzip2 ca-certificates file flex g++ gawk gcc git \
        help2man libncurses-dev libtool-bin make patch python3-dev rsync texinfo \
        unzip wget xz-utils \
    && rm -rf /var/lib/apt/lists/*

# same crosstool-NG as the native build (1.29.0.43_f2fa51d)
# A full commit fixes the build recipes and configuration vocabulary even
# when upstream's default branch advances. Keep the default synchronized
# with m68k_cross_on_debian.sh. An ARG override affects the checkout RUN
# and its dependents. It cannot change a previously built container.
ARG CT_NG_VERSION=f2fa51d9dbc47b5c1b8191af4eab003265c2812d
# Clone supplies Git history for checkout. Bootstrap generates the build
# system from the development tree. Configure probes host tools and writes
# Makefiles with a private install prefix. make uses the processor count
# visible to nproc for parallel jobs. install places ct-ng and its supporting
# files outside the temporary checkout so cleanup can discard Git and build
# files in this layer. This builds the toolchain generator, not yet GCC.
RUN git clone https://github.com/crosstool-ng/crosstool-ng /tmp/crosstool-ng \
    && cd /tmp/crosstool-ng \
    && git checkout ${CT_NG_VERSION} \
    && ./bootstrap \
    && ./configure --prefix=/opt/crosstool-ng \
    && make -j"$(nproc)" \
    && make install \
    && rm -rf /tmp/crosstool-ng

# ENV persists in this image and stages based on it. Prepending bin makes
# the pinned ct-ng win command lookup while retaining Debian utilities.
ENV PATH=/opt/crosstool-ng/bin:$PATH

# crosstool-NG rejects builds running as root by default.
# Keep package and generator installation privileged, then give compilation
# a writable home and prefix parent. Debian's usual useradd defaults create
# a matching private group. UID 1000 is explicit, GID allocation is implicit.
# chown resolves both names using this stage's account databases. If changing
# the base or UID, check id builder against the numeric cache owners below.
# A mismatch can prevent saving downloads even when the prefix is writable.
RUN useradd --create-home --uid 1000 builder \
    && mkdir -p /home/x-tools \
    && chown builder:builder /home/x-tools

########################################################################
# m68k-elf toolchain
# Inheriting the generator stage keeps its host tools, account and PATH.
# Changing a toolchain input here allows the generator install to stay cached.
FROM crosstool-ng AS build

# USER sets the identity for later RUNs and the default container process
# in this lineage. WORKDIR creates the build directory if needed and sets
# the current directory across instructions. ct-ng looks here for .config
# and treats this directory as CT_TOP_DIR.
USER builder
WORKDIR /home/builder/build

# Shared native/Docker configuration and version-specific local patches.
# crosstool-NG applies bundled patches followed by local patches.
# Local COPY reads relative to the context root and resolves relative
# destinations under WORKDIR. Directory copies transfer contents. USER alone
# does not assign ownership to copied files. --chown lets builder maintain
# the inputs during configuration and avoids a separate recursive chown.
#
# ct-ng-m68k-config.txt selects CT_ARCH_CPU="cpu32" with multilib disabled.
# There is no menu of alternate CPU libraries to repair a mismatched object.
# Binutils supplies target tools needed as GCC comes up. A cross compiler
# can then build target libraries, including newlib, before the finished
# C++ environment can use target C headers and link against those libraries.
#
# CT_LOCAL_PATCH_DIR expands to CT_TOP_DIR/patches. Preserve the layout
# patches/<component>/<version>/<number>-<description>.patch. For GCC 16.2.0
# 0001-libstdcxx-fix-math-module-exports.patch changes std-clib.cc.in in
# libstdc++-v3/src/c++23. Feature guards such as _GLIBCXX_HAVE_ACOSF keep
# using declarations consistent with the available math declarations.
# Unconditional exports can break module compilation even if application
# code never calls the missing function. Guards supply no missing functions.
COPY --chown=builder:builder ct-ng-m68k-config.txt .config
COPY --chown=builder:builder patches/ patches/

# Docker specific settings on top of the shared config:
# install to /home/x-tools/m68k-elf (same path as the old image), plain log output
# sed edits only the copied configuration. The native versioned prefix is
# replaced with the fixed path used by every consumer below. A prefix change
# must also reach COPY, PATH, CC, CXX and comparison commands. Disabling the
# progress bar makes captured build output readable without a terminal.
# upgradeconfig migrates the saved Kconfig settings to the pinned generator.
# Inspect its output after upgrades. sed can succeed without matching, and
# grep displays matching settings without asserting all four values.
# The shared inputs currently request GCC 16.2.0, binutils 2.47 and newlib
# 4.6.0.20260123. Review the resulting .config for any changed defaults.
# For example, the saved config selects CT_MPFR_V_4_2 and records 4.2.1.
# The pinned generator's config/versions/mpfr.in defaults to 4.2.2 for
# that selection. The upgraded native .config and both validated build
# logs show MPFR 4.2.2. Check the effective version after each upgrade.
RUN sed -i \
        -e 's|^CT_PREFIX_DIR=.*|CT_PREFIX_DIR="/home/x-tools/m68k-elf"|' \
        -e 's|^CT_LOG_PROGRESS_BAR=y|# CT_LOG_PROGRESS_BAR is not set|' \
        .config \
    && ct-ng upgradeconfig \
    && grep -E '^CT_(PREFIX_DIR|GCC_VERSION|BINUTILS_VERSION|NEWLIB_VERSION)=' .config

# source tarballs are kept in a cache mount between builds
# CT_LOCAL_TARBALLS_DIR points at HOME/src and CT_SAVE_TARBALLS enables
# reuse. BuildKit temporarily mounts a writable cache there, initialized
# with the specified numeric ownership when new. Downloads can survive a
# changed configuration without entering the image. Cache eviction should
# only cost another download if upstream sources are still available.
#
# CT_PARALLEL_JOBS=0 leaves job selection to ct-ng's automatic policy.
# This is separate from the earlier make -j. Check builder memory and disk
# space if compiler processes are killed or large object writes fail.
# ct-ng logs to build.log with log compression configured. On failure print
# the last 100 lines and propagate failure even if tail succeeds. Early
# failures may precede log creation. Use --progress=plain to capture output
# and look above final make errors for the first failed command.
RUN --mount=type=cache,target=/home/builder/src,uid=1000,gid=1000 \
    ct-ng build \
    || { tail -n 100 build.log; exit 1; }

########################################################################
# Reuse the native suite's Musashi revision, host build and CPU32 flags.
# Both emulator and test need these three products. Keeping their recipes
# here lets emulator skip the regression RUN and lets test reuse the same
# objects. Only this branch needs the tests context and Musashi checkout.
FROM build AS support

# Expose target-prefixed tools alongside Debian's native cc. Copying tests
# after ct-ng build keeps changes to test sources out of its cache key.
# The absolute WORKDIR selects tests/Makefile and its relative build paths.
ENV PATH=/home/x-tools/m68k-elf/bin:$PATH
COPY --chown=builder:builder tests/ /home/builder/tests/
WORKDIR /home/builder/tests
# The Makefile clones https://github.com/kstenerud/Musashi at 313ebf1
# when musashi/m68k.h is absent. HOSTCC (default cc) builds m68kmake and
# runs it to generate m68kops.c. It then links the CPU core, SoftFloat and
# m68krun.c with host libm. Cross-compiling these programs would leave the
# Linux builder unable to execute them directly.
#
# In contrast, m68k-elf-gcc -mcpu=cpu32 assembles crt0.S and compiles
# syscalls.c into relocatable target objects. test.ld supplies addresses
# at application link time. crt0.o supplies reset vectors, clears .bss,
# runs constructors via __libc_init_array, calls main and passes its result
# to exit. syscalls.o connects newlib to simulated I/O and heap storage.
# The runner uses Musashi's 68020 mode. That CPU accepts extra instructions
# and lacks CPU32-specific operations. Check target code separately below.
RUN make build/m68krun build/crt0.o build/syscalls.o

# Keep the entire build tree and run every regression during the test build.
# This FROM retains host compilers, development packages, the ct-ng working
# tree, installed prefix, tests and Musashi sources. These and the generated
# test files account for the size difference from the runtime distribution.
FROM support AS test
# Include optional comparison scripts for manual investigation. make check
# does not invoke them. Copying them here isolates changes from support.
COPY --chown=builder:builder tools/ /home/builder/tools/
# The default Makefile regression graph is check -> cpu32, run, cxx23.
#   cpu32 asks GCC for the selected libc.a, libm.a and libgcc.a, verifies
#   their presence and checks them plus newlib_test.elf with cpu32_check.py.
#   The script compares objdump -d output for m68k:cpu32 and m68k:68020 by
#   archive member, section and address. A CPU32 .short decoded as an
#   instruction on 68020 is suspect. A heuristic skips inline switch tables.
#   This depends on disassembler coverage and distinguishing data from code.
#   It does not scan every installed archive or prove hardware correctness.
#
#   run converts the linked ELF to a flat image with objcopy -O binary.
#   m68krun loads it at zero and executes from the reset vectors. The C
#   tests exercise strings, conversions, memory allocation, math and libgcc
#   helpers. -fno-builtin encourages real library calls. Informational format
#   probes are separate from assertions. The failure count becomes the exit
#   status. Runner diagnostics include cycle limit (124), exception (125)
#   and load failure (126).
#
#   cxx23 builds, checks both linked ELFs and runs both flat images.
#   The Makefile derives the bits directory from g++'s libstdc++.a location
#   and version. With -std=gnu++23 -fmodules, -fmodule-only -c translates
#   std.cc first and then std.compat.cc into compiled module interfaces
#   under build/cxx23/gcm.cache. Importers compile from the same directory
#   to find them. Interfaces describe declarations for compilation. Linking
#   still needs the implementation libraries and startup objects.
#   std_test exercises vector sorting and strings. std_compat_test checks
#   both global and std namespace math names. A passing run covers these
#   examples only. Neither ordering nor emulation tests all library exports.
RUN make check
# RUN gates the image build on success unless its layer is reused. Exec-form
# CMD stores a default argument vector with no shell expansion. It runs in
# /home/builder/tests as builder. A command after the image name replaces it.
# To force recompilation in a disposable container while retaining Musashi
#   docker run --rm m68k-toolchain:test sh -ec 'make clean && make check'
CMD ["make", "check"]

########################################################################
# runtime image: Debian slim + make + the toolchain
# Start a separate Debian filesystem for both lightweight distributions.
# This drops the builder account, ct-ng PATH, source and object trees, host
# development packages and test environment from their ancestry. Removing
# those trees after inheriting build would still distribute the lower layers.
# The default user here is Debian's root, including for writes to bind mounts.
FROM debian:${DEBIAN_RELEASE}-slim AS toolchain

# Redeclare the build argument on this independent branch. make is the only
# explicit addition for driving project Makefiles. The base supplies the
# shell and basic utilities. Projects needing other generators or host
# compilers must supply them separately.
ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
    && apt-get install -y --no-install-recommends make \
    && rm -rf /var/lib/apt/lists/*

# COPY --from reads from the named stage's filesystem root regardless of
# its WORKDIR. Keep the whole installed prefix together so GCC can locate
# internal programs, target headers, libraries and binutils. The copy
# includes anything installed there, even if it is only useful for debugging.
#
# Host binaries still need their Linux loader and any dynamically linked
# libraries. COPY does not resolve those dependencies. Target libc.a cannot
# supply a missing host library. After changing Debian or build options,
# inspect ldd output for trusted installed executables including cc1plus,
# then compile and link in the slim environment. A driver version check
# alone never exercises all subprocesses. No fixed shared library inventory
# is assumed here.
COPY --from=build /home/x-tools/m68k-elf /home/x-tools/m68k-elf

# The inherited PATH now comes from slim. Prefix it for commands such as
# m68k-elf-objcopy. CC and CXX give build systems that honor these variables
# absolute driver paths. Makefiles can override environment settings. Check
# the actual command lines for CPU flags and target-prefixed tools.
ENV PATH=/home/x-tools/m68k-elf/bin:$PATH
ENV CC=/home/x-tools/m68k-elf/bin/m68k-elf-gcc
ENV CXX=/home/x-tools/m68k-elf/bin/m68k-elf-g++

# /src is the default current directory and a convenient project mount.
# Exec-form CMD starts Bash for interactive use with -it. It does not change
# the shell used by Dockerfile RUN. Supplying make replaces Bash entirely.
WORKDIR /src
CMD ["/bin/bash"]

# Copy only the installed tools and board support into the thin image.
# Inherit the slim compiler, /src, root identity and Bash default. Of the
# two lightweight images, only emulator adds Python. The checker uses
# /usr/bin/env python3 and standard modules including argparse and
# subprocess to drive objdump.
# The native runner itself executes without Python.
FROM toolchain AS emulator
RUN apt-get update \
    && apt-get install -y --no-install-recommends python3-minimal \
    && rm -rf /var/lib/apt/lists/*

# M68K_BSP names the emulator board support package for link commands and
# Makefile lookup. Setting it does not implicitly select a linker script.
ENV M68K_BSP=/opt/m68k/emulator
# Install the host executable and script on PATH. Octal 755 gives the owner
# write access and everyone read and execute access. Multiple sources use a
# directory destination. The checker needs the cross objdump on PATH too.
COPY --from=support --chmod=755 /home/builder/tests/build/m68krun /home/builder/tests/cpu32_check.py /usr/local/bin/
# The three target files form a contract with m68krun.c. test.ld places
# vectors first in one writable, executable 1 MiB RAM at 0x000000-0x0fffff.
# The initial stack pointer is 0x100000. .data arrives in the loaded image
# and .bss occupies memory without taking space in the binary. Heap growth
# from end via sbrk reserves 0x8000 bytes below the stack top. This limit
# does not detect actual stack overflow.
#
# syscalls.o writes console bytes to 0xf00000 and exit status to 0xf00004.
# Reads return EOF. The startup fault handler reports the vector at 0xf00008
# and PC at 0xf0000c, stopping the runner. These addresses belong to the
# simulation. On physical CPU32 hardware, the board support package must
# provide target-specific vectors, memory layout, startup code and drivers.
# Do not assume the simulated RAM layout or exit register exists on hardware.
COPY --from=support /home/builder/tests/build/crt0.o /home/builder/tests/build/syscalls.o /home/builder/tests/test.ld /home/builder/tests/Makefile ${M68K_BSP}/
# Retain the upstream Musashi header and SoftFloat README alongside the
# distribution for their attribution and redistribution information. Review
# both at each revision change and check the terms for all shipped components
# before redistribution. These copies alone are no licensing audit.
COPY --from=support /home/builder/tests/musashi/m68k.h /home/builder/tests/musashi/softfloat/README.txt /usr/local/share/doc/m68krun/

# Run this from the repository root. The read-only mount supplies the test
# application. The packaged Makefile provides the modules target here, while
# the full check target needs the source tree in the test image. A temporary
# working directory gives each invocation a fresh gcm.cache. In a persistent
# workspace regenerate interfaces after changing compiler, headers or flags
# because Make timestamps alone cannot track all these inputs.
#
#   docker run --rm -v "$PWD":/src:ro m68k-toolchain:emulator sh -ec '
#     cd "$(mktemp -d)"
#     flags="-mcpu=cpu32 -O2 -std=gnu++23 -fmodules"
#     make -f "$M68K_BSP/Makefile" modules CXXBUILD=. CXXFLAGS="$flags"
#     bsp="$M68K_BSP"
#     set -- -nostdlib -T "$bsp/test.ld" -Wl,--gc-sections -Wl,--no-warn-rwx-segments
#     set -- "$@" "$bsp/crt0.o" /src/tests/std_compat_test.cpp "$bsp/syscalls.o"
#     "$CXX" $flags "$@" -Wl,--start-group -lstdc++ -lm -lc -lgcc -Wl,--end-group -o app.elf
#     cpu32_check.py app.elf
#     m68k-elf-objcopy -O binary app.elf app.bin
#     m68krun app.bin
#   '
# set -- builds a quoted argument list for the driver.
# Here -nostdlib gives the link command control over startup and libraries.
# The linker group rescans archives for circular references. Section garbage
# collection drops unused sections. The RWX warning is suppressed for this
# single simulated RAM region. Check the ELF before losing section metadata
# in the flat binary. sh -e stops the sequence on a failed check.
#
########################################################################
# Compiler Explorer (godbolt.org's open-source site) for the CPU32 toolchain
#
# explorer = emulator + Node.js + a pinned Compiler Explorer build, configured
# for C and C++ with this toolchain. In the browser you get the assembly view,
# the object view (objdump) and execution in m68krun, which also warns when a
# program contains instructions the CPU32 cannot execute. See README.md.
#   docker build --target explorer -t m68k-toolchain:explorer .
#   docker run --rm -p 127.0.0.1:10240:10240 m68k-toolchain:explorer
#   open http://localhost:10240/
# Publish the port on 127.0.0.1 only: this local instance runs without a
# sandbox and compiles whatever is submitted, with any compiler options.
#
# Build stage: the official Node.js image supplies node and npm. Fetching one
# commit by hash keeps the image reproducible and the download small.
# CYPRESS_INSTALL_BINARY=0 skips Cypress, CE's browser-test tool, which would
# otherwise download a large desktop application the server never uses.
# npm ci installs the locked dependencies, webpack bundles the browser code,
# ts-compile builds the server into out/dist, and the disassembler scripts are
# copied as CE's own "make scripts" target does. npm prune then removes the
# development-only packages.
FROM node:${NODE_VERSION}-${DEBIAN_RELEASE}-slim AS explorer-build
ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates git \
    && rm -rf /var/lib/apt/lists/*
# Compiler Explorer revision; update deliberately and retest (see docs/DEVELOPMENT.md).
ARG CE_REVISION=e8a031ea54e279a3a62d966ba28354d33c8d750c
WORKDIR /opt/compiler-explorer
RUN git init -q \
    && git remote add origin https://github.com/compiler-explorer/compiler-explorer \
    && git fetch -q --depth 1 origin ${CE_REVISION} \
    && git checkout -q FETCH_HEAD \
    && rm -rf .git
ENV CYPRESS_INSTALL_BINARY=0
RUN npm ci --no-audit --no-fund \
    && npm run webpack \
    && npm run ts-compile \
    && mkdir -p out/dist/etc/scripts/disasms \
    && cp -r etc/scripts/disasms/. out/dist/etc/scripts/disasms/ \
    && npm prune --omit=dev --no-audit --no-fund \
    && npm cache clean --force

# Runtime stage: inherit the emulator image (toolchain, m68krun, cpu32_check.py,
# board support in M68K_BSP) and add node plus the built site. The node binary
# links against the C and C++ runtime libraries of the same Debian release.
FROM emulator AS explorer
# CE runs file(1) on every linked program before executing it; the slim base
# does not include it.
ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
    && apt-get install -y --no-install-recommends file \
    && rm -rf /var/lib/apt/lists/*
COPY --from=explorer-build /usr/local/bin/node /usr/local/bin/node
COPY --from=explorer-build /opt/compiler-explorer /opt/compiler-explorer
# m68k-ce-cc is installed under two names, m68k-ce-gcc and m68k-ce-g++: it
# passes compile-only runs through and adds startup code, system calls, linker
# script and libraries when Compiler Explorer links. m68k-ce-run checks a
# linked program for CPU32 compatibility and runs it in m68krun.
COPY --chmod=755 explorer/m68k-ce-cc explorer/m68k-ce-run /usr/local/bin/
RUN ln -s m68k-ce-cc /usr/local/bin/m68k-ce-gcc \
    && ln -s m68k-ce-cc /usr/local/bin/m68k-ce-g++
# Local configuration overrides CE's defaults: only this compiler for C and
# C++. The compiler label takes its version from the installed GCC, so it
# cannot go stale after a toolchain upgrade.
COPY explorer/c.local.properties explorer/c++.local.properties \
     explorer/compiler-explorer.local.properties /opt/compiler-explorer/etc/config/
RUN v=$(m68k-elf-gcc -dumpfullversion) \
    && sed -i "s/@GCC_VERSION@/$v/" \
        /opt/compiler-explorer/etc/config/c.local.properties \
        /opt/compiler-explorer/etc/config/c++.local.properties
# Run the site as an unprivileged user. CE writes its compilation cache and
# short-link storage (localStorageFolder) under out/ and temporary files under
# /tmp. The rest of the checkout stays root-owned and read-only to ce.
RUN useradd --system --create-home ce \
    && mkdir -p /opt/compiler-explorer/out/compiler-cache \
        /opt/compiler-explorer/out/storage \
    && chown -R ce /opt/compiler-explorer/out
USER ce
WORKDIR /opt/compiler-explorer
ENV NODE_ENV=production
EXPOSE 10240
# --language limits startup to C and C++; other languages' default compilers
# are not installed here. Without --host, CE listens on all interfaces of the
# container, which the port mapping above then restricts to the host.
CMD ["node", "./out/dist/app.js", "--static", "./out/webpack/static", "--language", "c", "c++"]

# Keep the lightweight image as the default for unqualified builds.
# Docker selects the last stage unless --target names another one. This
# last FROM deliberately branches from toolchain. BuildKit follows only
# required dependencies, so a plain build needs neither support nor test.
# It can finish without fetching Musashi or executing any regression.
#   docker build -t m68k-toolchain:runtime .
# In a firmware project with a board-specific Makefile, mount the sources
# and use the project's startup code, linker script and device support.
#   docker run --rm -it -v "$PWD":/src m68k-toolchain:runtime
#   docker run --rm -v "$PWD":/src m68k-toolchain:runtime make
# Use --user "$(id -u):$(id -g)" before the image name for host-owned output
# on Linux when the project can run under that numeric identity.
FROM toolchain AS runtime
#
# Maintenance and reproducibility
# ==============================
#
# Cache behavior
#   BuildKit can reuse an instruction result given matching inputs and parent
#   state. COPY checks file content and relevant metadata. Touching a file
#   alone is insufficient. Editing the configuration or patches can rerun
#   the expensive compiler build. Editing tests affects support and its
#   consumers. A cached RUN never checks whether an upstream URL changed.
#   A layer hit skips the command entirely. A download cache hit still
#   requires unpacking, patching and compiling when ct-ng build runs.
#
#   For a deliberate rebuild with refreshed base and uncached instructions
#     docker build --pull --no-cache --progress=plain --target test -t m68k-toolchain:test .
#   This can still use the tarball mount. To test downloads from scratch,
#   use a fresh isolated BuildKit builder with no imported cache. Avoid
#   clearing a shared builder just to investigate one project.
#
# Updating inputs
#   Keep the native script and Docker ARG aligned when changing ct-ng.
#   Verify the chosen commit includes recipes for the requested versions.
#   Upgrade a working copy of the shared config with that generator, select
#   versions via ct-ng menuconfig and review related Kconfig selections and
#   checksums before updating the shared file. Preserve the native prefix
#   expression and review the Docker-only substitutions separately.
#   Rebase local patches on the new component after bundled patches. Check
#   for upstream fixes before carrying patches forward. Use the exact new
#   version directory and ordered filenames. Inspect patch logs for missing
#   patches, rejected hunks or unexpected offsets. Recompile both modules.
#   Update MUSASHI_REV in tests/Makefile for both native and Docker tests.
#   Use a fresh checkout for verification. The existing header target can
#   otherwise skip checkout locally. Review generated opcodes, runner API,
#   SoftFloat dependencies and notices when changing the revision.
#
# Diagnosis and release checks
#   Isolate generator setup with --target crosstool-ng or compiler problems
#   with --target build. A failed RUN does not yield a completed stage.
#   For an interactive reproduction after generator setup, mount the inputs
#   read-only and copy them into a writable directory as builder before
#   repeating the configuration and build commands above. Check network and
#   certificate errors separately from checksum, patch and compiler errors.
#   For regression failures, inspect the reported archive member or ELF,
#   link map, exception PC and disassembly before changing target flags.
#
#   With the native installation on PATH, compare normalized static archives
#   from the same source revision using the test image's bundled scripts.
#     export PATH="$HOME/x-tools/m68k-elf/bin:$PATH"
#     sh tools/libhash.sh "$HOME/x-tools/m68k-elf" > native.sha
#     docker run --rm m68k-toolchain:test sh ../tools/libhash.sh /home/x-tools/m68k-elf > docker.sha
#     diff -u native.sha docker.sha
#   libhash.sh strips debug data and uses deterministic archive metadata
#   before reporting shortened SHA-256 hashes. Drill down with libmembers.sh
#   using absolute archive paths because the script changes directories.
#     sh tools/libmembers.sh "$HOME/x-tools/m68k-elf/m68k-elf/lib/libc.a" > native.txt
#     docker run --rm m68k-toolchain:test sh ../tools/libmembers.sh /home/x-tools/m68k-elf/m68k-elf/lib/libc.a > docker.txt
#     diff -u native.txt docker.txt
#   Embedded __FILE__ strings can survive stripping. Path counts are clues,
#   and differences still warrant inspection. Matching abbreviated hashes
#   alone cannot establish byte identity or functional equivalence.
#
#   After changes, run native make -C tests check with fresh test products,
#   rebuild all three variants and run the clean test command above. Exercise
#   both slim images separately since tests inherit more host dependencies.
#   Validate hardware-specific firmware on the intended board separately.
#
#   After validating the local images, give each a second tag identifying
#   the GCC version, target CPU and role. These commands do not publish them.
#     docker tag m68k-toolchain:runtime m68k-toolchain:16.2.0-cpu32-runtime
#     docker tag m68k-toolchain:emulator m68k-toolchain:16.2.0-cpu32-emulator
#     docker tag m68k-toolchain:test m68k-toolchain:16.2.0-cpu32-test
#   Record the repository revision, arguments, platform, resolved base
#   digest, package versions and resulting image IDs. Tags can move.
#   Debian repositories, the base tag, the frontend and source availability
#   can change. Pins and a shared configuration help comparisons but cannot
#   guarantee a bit-for-bit reproducible image.
