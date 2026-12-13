# syntax=docker/dockerfile:1
#
# Bare-metal m68k-elf cross-toolchain for CPU32.
# Host architecture: x86-64 Linux (linux/amd64).
#
# Build with --target runtime (default), emulator or test.
# See README.md for tags and examples.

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
# Reuse the native suite's Musashi revision, host build and CPU32 flags.
FROM build AS support

ENV PATH=/home/x-tools/m68k-elf/bin:$PATH
COPY --chown=builder:builder tests/ /home/builder/tests/
WORKDIR /home/builder/tests
RUN make build/m68krun build/crt0.o build/syscalls.o

# Keep the entire build tree and run every regression during the test build.
FROM support AS test
COPY --chown=builder:builder tools/ /home/builder/tools/
RUN make check
CMD ["make", "check"]

########################################################################
# runtime image: Debian slim + make + the toolchain
FROM debian:${DEBIAN_RELEASE}-slim AS toolchain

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

# Copy only the installed tools and board support into the thin image.
FROM toolchain AS emulator
RUN apt-get update \
    && apt-get install -y --no-install-recommends python3-minimal \
    && rm -rf /var/lib/apt/lists/*

ENV M68K_BSP=/opt/m68k/emulator
COPY --from=support --chmod=755 /home/builder/tests/build/m68krun /home/builder/tests/cpu32_check.py /usr/local/bin/
COPY --from=support /home/builder/tests/build/crt0.o /home/builder/tests/build/syscalls.o /home/builder/tests/test.ld /home/builder/tests/Makefile ${M68K_BSP}/
COPY --from=support /home/builder/tests/musashi/m68k.h /home/builder/tests/musashi/softfloat/README.txt /usr/local/share/doc/m68krun/

# Keep the lightweight image as the default for unqualified builds.
FROM toolchain AS runtime
