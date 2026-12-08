# m68k-toolchain

## Native Cross (Debian / Ubuntu / Fedora / WSL)

`./m68k_cross_on_debian.sh`

The script:
- installs the build dependencies with `apt-get` or `dnf` (uses `sudo` only for missing packages)
- clones and builds [crosstool-NG](https://github.com/crosstool-ng/crosstool-ng) into `.crosstool/`
- builds the toolchain from `ct-ng-m68k-config.txt` (GCC 16.2, binutils 2.47, newlib 4.6) in `.crosschainbuild/`

### Naming

- target tuple: `m68k-elf` (vendor omitted), so the tools are `m68k-elf-gcc`, `m68k-elf-g++`, `m68k-elf-as`, `m68k-elf-ld`, `m68k-elf-objdump`, ...
- default CPU: `cpu32` (`-mcpu=cpu32` is implied, other CPUs can still be chosen with `-mcpu=`)
- install folder: `~/x-tools/m68k-elf-gcc-<gcc version>-x64-linux`, e.g. `~/x-tools/m68k-elf-gcc-16.2.0-x64-linux`
- symlink: `~/x-tools/m68k-elf` -> the folder above, updated by the script after each build

```
~/x-tools/
├── m68k-elf -> m68k-elf-gcc-16.2.0-x64-linux
└── m68k-elf-gcc-16.2.0-x64-linux/
    └── bin/m68k-elf-gcc ...
```

Use the toolchain through the symlink, so the PATH does not change when GCC is updated
(same paths as the Vagrant and Docker builds below):

`export PATH=$HOME/x-tools/m68k-elf/bin:$PATH`

`m68k-elf-gcc --version`

`m68k-elf-gcc -mcpu=cpu32 -O2 -c test.c`

Builds before this change were named `m68k-unknown-elf-*` and installed in `~/x-tools/m68k-unknown-elf`;
that folder can be removed (`chmod -R u+w` first, it is read-only).

The naming comes from these settings in `ct-ng-m68k-config.txt`:

```
CT_OMIT_TARGET_VENDOR=y
CT_TARGET_VENDOR=""
CT_ARCH_CPU="cpu32"
CT_PREFIX_DIR="${CT_PREFIX:-${HOME}/x-tools}/m68k-elf-gcc-${CT_GCC_VERSION}-x64-linux"
```

`CT_TARGET_VENDOR=""` alone is not enough: crosstool-NG canonicalises the tuple with `config.sub`,
which puts `unknown` back unless `CT_OMIT_TARGET_VENDOR=y` is set.

Notes:
- the script unsets `LD_LIBRARY_PATH` for the build because crosstool-NG refuses to run with it set
- crosstool-NG is cloned from master, so `ct-ng upgradeconfig` may move to a newer point release in the same GCC series (e.g. 13.2 -> 13.5)
- a new GCC version installs into its own folder; older folders stay until removed and the `m68k-elf` symlink moves to the new one
- the installed toolchain is read-only (`CT_PREFIX_DIR_RO`); use `chmod -R u+w` before deleting it by hand
- create `~/src` to cache downloaded source tarballs between builds
- the full build takes about 10 minutes on a 24-core machine

### Known limitation: C99 math in C++ `std::`

The build log contains about 125 `[ERROR]` lines like

```
[ERROR]    std.cc:3907:14: error: 'acoshf' has not been declared in 'std'
...
Cannot compile std module
```

They are not fatal and the build completes. Cause:

1. on m68k `long double` is the 96-bit extended type, not the same as `double`
2. newlib's `math.h` declares the C99 `long double` functions (`acoshl`, `exp2l`, `roundl`, `fmal`, ...)
   only when `long double` equals `double` (`_LDBL_EQ_DBL`) or on a few listed platforms; m68k is not one of them
3. libstdc++ configure checks "ISO C99 function support for C++11 in `<math.h>`" as one all-or-nothing test;
   the missing `l` functions fail it, so the whole feature is disabled
4. libstdc++ then does not export any of the C99 math functions into `std::`, including the `float` and `double`
   ones that newlib does have
5. GCC 16 tries to precompile the C++23 `import std` module, which references all of them, fails,
   prints `Cannot compile std module` and continues

| | works? |
|---|---|
| C code with `<math.h>` (`roundf`, `fma`, ...) | yes |
| C++ calling the global names (`::roundf(x)`, `roundf(x)`) | yes |
| C++ `std::roundf`, `std::fma`, `std::trunc`, ... | no (same with GCC 13) |
| C++23 `import std;` | no |

Workaround: in C++ use the global C names from `<math.h>` instead of the `std::` versions.

## Vagrant Cross

build

`export VAGRANT_LOG='info'`

`vagrant up`


in powershell:
`>PS`

`[Environment]::SetEnvironmentVariable("VAGRANT_LOG", "info", "User")`

`vagrant up --debug 2>&1 | Tee-Object -FilePath ".\vagrant.log`


run
`vagrant ssh`

`[vagrant@localhost ~]$ $CC -v`

## Docker (multi-stage, 64-bit Intel Linux)

`Dockerfile` in the repository root builds the same toolchain as the native script
(`ct-ng-m68k-config.txt`) for linux/amd64:

- stage `crosstool-ng`: Debian trixie with the build dependencies and crosstool-NG `f2fa51d`
- stage `build`: `ct-ng build` into `/home/x-tools/m68k-elf`; downloaded sources are kept in a build cache
- final image: `debian:trixie-slim` + `make` + the toolchain (about 280 MB); `CC`, `CXX` and `PATH` point at `m68k-elf-*`

build (about 15 minutes):

`docker build -t m68kcross .`

use, compiling the current directory:

`docker run -it --rm -v "$PWD":/src m68kcross`

`docker run --rm -v "$PWD":/src m68kcross make`

The container runs as root, so files it creates in `/src` are owned by root;
add `--user "$(id -u):$(id -g)"` to keep your own ownership.

If `docker build` fails with `stat ~/.docker/buildx/instances: permission denied`,
the buildx folder is owned by root: `sudo chown -R "$USER" ~/.docker/buildx`

## Docker Cross (old, virt/)
Docker on Windows using Vagrant and accessible via Ubuntu on Windows (WSL)
[GitHub vagrant-wsl-docker](https://github.com/haxorof/vagrant-wsl-docker)

test it:

windows

`set DOCKER_HOST=tcp://127.0.0.1:2375`

`docker info`

build

`docker build -t m68kcross .`

`docker buildx build -t m68kcross:11.2 . --load --builder "$(docker buildx create --driver-opt env.BUILDKIT_STEP_LOG_MAX_SIZE=100000000 --driver-opt env.BUILDKIT_STEP_LOG_MAX_SPEED=10000000)"`

push
`docker image push mrszb/m68kcross:VER m68kcross:11.2`

`docker tag HASH mrszb/m68kcross:VER`

`docker push mrszb/m68kcross:VER`

run
`docker run -i -t m68kcross`

`docker run -i -t m68kcross  /bin/bash ./entry-point.sh`

`docker run -i -v /c/Users:/data -t m68kcross /bin/bash`
