# syntax=docker/dockerfile:1
#
# m68k-elf cross toolchain for 64-bit Intel Linux (linux/amd64), multi-stage:
# the toolchain is built in a large build stage and only the finished
# toolchain is copied into a slim runtime image.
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
# CPU32 instruction check of libc.a, libm.a, libgcc.a and a newlib test
# program run bare metal in the Musashi 680x0 emulator (see tests/)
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
