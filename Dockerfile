# syntax=docker/dockerfile:1
#
# Bare-metal m68k-elf cross-toolchain for CPU32.
# Host architecture: x86-64 Linux (linux/amd64).
#
# Multi-stage build:
#   crosstool-ng - build dependencies and pinned crosstool-NG
#   build        - build and install the cross-toolchain
#   test         - optional CPU32, Newlib and C++23 regression tests
#   runtime      - slim Debian image with the installed toolchain
#
# Only the finished toolchain is copied into the final runtime image.
#
#   docker build -t m68kcross .
#   docker run -it --rm -v "$PWD":/src m68kcross

ARG DEBIAN_RELEASE=trixie

########################################################################
# crosstool-NG
FROM debian:${DEBIAN_RELEASE}-slim AS crosstool-ng

ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        autoconf automake bison bzip2 ca-certificates file flex g++ gawk gcc git \
        help2man libncurses-dev libtool-bin make patch python3-dev rsync texinfo \
        unzip wget xz-utils \
    && rm -rf /var/lib/apt/lists/*

# same crosstool-NG as the native build (1.29.0.43_f2fa51d)
ARG CT_NG_VERSION=f2fa51d9dbc47b5c1b8191af4eab003265c2812d
RUN git clone https://github.com/crosstool-ng/crosstool-ng /tmp/crosstool-ng \
    && cd /tmp/crosstool-ng \
    && git checkout ${CT_NG_VERSION} \
    && ./bootstrap \
    && ./configure --prefix=/opt/crosstool-ng \
    && make -j"$(nproc)" \
    && make install \
    && rm -rf /tmp/crosstool-ng

ENV PATH=/opt/crosstool-ng/bin:$PATH

# crosstool-NG refuses to run as root
RUN useradd --create-home --uid 1000 builder \
    && mkdir -p /home/x-tools \
    && chown builder:builder /home/x-tools

########################################################################
# m68k-elf toolchain
FROM crosstool-ng AS build

USER builder
WORKDIR /home/builder/build

# Shared native/Docker configuration and version-specific local patches.
# crosstool-NG applies bundled patches followed by local patches.
COPY --chown=builder:builder ct-ng-m68k-config.txt .config
COPY --chown=builder:builder patches/ patches/

# Docker specific settings on top of the shared config:
# install to /home/x-tools/m68k-elf (same path as the old image), plain log output
RUN sed -i \
        -e 's|^CT_PREFIX_DIR=.*|CT_PREFIX_DIR="/home/x-tools/m68k-elf"|' \
        -e 's|^CT_LOG_PROGRESS_BAR=y|# CT_LOG_PROGRESS_BAR is not set|' \
        .config \
    && ct-ng upgradeconfig \
    && grep -E '^CT_(PREFIX_DIR|GCC_VERSION|BINUTILS_VERSION|NEWLIB_VERSION)=' .config

# source tarballs are kept in a cache mount between builds
RUN --mount=type=cache,target=/home/builder/src,uid=1000,gid=1000 \
    ct-ng build \
    || { tail -n 100 build.log; exit 1; }

########################################################################
# optional self-test, not part of the image:
#   docker build --target test .
# Regression coverage:
#   - CPU32 instruction checks of libc.a, libm.a and libgcc.a
#   - Newlib runtime regression (60 checks)
#   - C++23 std and std.compat module generation and compilation
#   - CPU32 instruction checks of all regression executables
#   - Bare-metal execution in the Musashi 68020 emulator
#
# Musashi emulates a 68020, not CPU32. The separate static instruction
# checks detect unsupported instructions in the checked artifacts.
FROM build AS test

COPY --chown=builder:builder tests/ /home/builder/tests/
ENV PATH=/home/x-tools/m68k-elf/bin:$PATH
RUN make -C /home/builder/tests check

########################################################################
# runtime image: Debian slim + make + the toolchain
FROM debian:${DEBIAN_RELEASE}-slim

ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
    && apt-get install -y --no-install-recommends make \
    && rm -rf /var/lib/apt/lists/*

COPY --from=build /home/x-tools/m68k-elf /home/x-tools/m68k-elf

ENV PATH=/home/x-tools/m68k-elf/bin:$PATH
ENV CC=/home/x-tools/m68k-elf/bin/m68k-elf-gcc
ENV CXX=/home/x-tools/m68k-elf/bin/m68k-elf-g++

WORKDIR /src
CMD ["/bin/bash"]
