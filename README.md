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
(same path as the Docker build below):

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
- crosstool-NG is cloned from master, so `ct-ng upgradeconfig` may move to a newer point release in the same GCC series (e.g. 13.2 -> 13.5);
  the Docker build pins crosstool-NG `f2fa51d`, so the two builds can drift apart over time
- a new GCC version installs into its own folder; older folders stay until removed and the `m68k-elf` symlink moves to the new one
- the installed toolchain is read-only (`CT_PREFIX_DIR_RO`); use `chmod -R u+w` before deleting it by hand
- create `~/src` to cache downloaded source tarballs between builds; without it the build warns
  `Directory '~/src' does not exist` and downloads everything again next time
- the full build takes about 13 minutes on a 16-core Ryzen 9 3950X
- the log ends with about 120 `[ERROR]` lines from the C++ `std` module; they are expected and the
  build still succeeds, see [Known limitations](#known-limitations)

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

quick test (PowerShell or bash): compile a small function from stdin and disassemble it

```
echo 'int add(int a, int b) { return a + b; }' | docker run --rm -i m68kcross sh -c "m68k-elf-gcc --version | head -1 && m68k-elf-gcc -O2 -x c -c - -o /tmp/t.o && m68k-elf-objdump -d /tmp/t.o"
```

expected: `m68k-elf-gcc (crosstool-NG ...) 16.2.0`, then the disassembly of `add`
(`move.l 8(%sp),%d0`, `add.l 4(%sp),%d0`, `rts` or similar). This only compiles; linking a
bare-metal program needs a linker script and startup code for the board.

The container runs as root, so files it creates in `/src` are owned by root;
add `--user "$(id -u):$(id -g)"` to keep your own ownership.

If `docker build` fails with `stat ~/.docker/buildx/instances: permission denied`,
the buildx folder is owned by root: `sudo chown -R "$USER" ~/.docker/buildx`

## Testing the toolchain

`tests/` checks that the toolchain produces working CPU32 code with a working newlib:

- **CPU32 instruction check** (`cpu32_check.py`): disassembles `libc.a`, `libm.a`, `libgcc.a`
  and the test program and fails on any instruction the CPU32 cannot execute (bit-field ops,
  CAS, FPU opcodes, memory-indirect addressing, ...). It catches libraries that were quietly
  built for the 68020.
- **newlib run test** (`newlib_test.c`): 60 checks of stdio, string.h, stdlib, malloc,
  setjmp/longjmp, ctype, libm and libgcc's 64-bit and soft-float helpers, built with its own
  startup code (`crt0.S`), system calls (`syscalls.c`) and linker script (`test.ld`), and run
  bare metal in `m68krun`, a small runner around the [Musashi](https://github.com/kstenerud/Musashi)
  680x0 core. The exit status is the number of failed checks.

Musashi emulates a 68020, not a CPU32, so a 68020-only instruction would run there without
complaint; that is why the static check is a separate step.

The test also prints, as information only, which optional newlib formats this configuration
has: `%f`, `%lld` and C99 formats such as `%zu` are off in `ct-ng-m68k-config.txt`
(see [Known limitations](#known-limitations)).

Docker (uses the `build` stage, which has the host compiler, python3 and git; the final image is unchanged):

`docker build --target test .`

native, with the toolchain on `PATH`:

```
export PATH=$HOME/x-tools/m68k-elf/bin:$PATH
make -C tests            # check = cpu32 + run
```

`make -C tests cpu32` and `make -C tests run` run the two parts on their own.
The first run clones Musashi into `tests/musashi`.

A passing run ends with

```
cpu32_check: .../m68k-elf/lib/libc.a: 57390 instructions, OK
cpu32_check: .../m68k-elf/lib/libm.a: 39715 instructions, OK
cpu32_check: .../m68k-elf/16.2.0/libgcc.a: 14700 instructions, OK
...
newlib_test: 60 checks, 0 failed -> PASS
[m68krun] stopped after 2446133 cycles, exit status 0
```

(GCC 16.2.0, binutils 2.47, newlib 4.6.0, native build). About 2.4 million cycles is
0.15 s on a 16.78 MHz MC68340.

### Board support: system call names

`tests/syscalls.c` is a minimal example of the functions newlib needs from a board:
`write`, `read`, `sbrk`, `close`, `fstat`, `isatty`, `lseek` and `_exit` (plus `getpid`, `kill`).

On m68k, newlib's reentrant wrappers (`_write_r`, `_sbrk_r`, ...) call the **plain** Unix names
(`write`, `sbrk`, ...), not the underscored `_write`, `_sbrk` that most other newlib targets use:
the m68k port is built with `MISSING_SYSCALL_NAMES`, because libgloss for m68k uses the plain
names. A board support file written for the underscored names fails to link with errors like

```
libc.a(libc_a-writer.o): in function `_write_r': undefined reference to `write'
```

`tests/syscalls.c` defines the plain names and the underscored ones as aliases, so it links with
either convention. `_exit` is underscored on every target.

## Known limitations

### printf/scanf: no `%f`, `%lld` or C99 formats

newlib is built without these optional parts of formatted I/O, to keep printf small
(`ct-ng-m68k-config.txt`):

```
# CT_LIBC_NEWLIB_IO_FLOAT is not set     %f %e %g
# CT_LIBC_NEWLIB_IO_LL is not set        %lld %llu %llx
# CT_LIBC_NEWLIB_IO_C99FMT is not set    %zu %jd %td %hhd %a ...
```

An unsupported conversion is not just printed wrong, it also leaves its argument (or half of it)
unread, so **every later conversion in the same call reads the wrong data**:

| call | prints | why |
|---|---|---|
| `printf("%f\|%d", 1.5, 9)` | `f\|1073217536` | `f` is echoed; `%d` reads the high word of the double 1.5 (`0x3FF80000`) |
| `printf("%lld\|%d", 12345678901LL, 9)` | `2\|-539222987` | `ll` is read as `l`: 32 of 64 bits (`0x2`); `%d` gets the low word (`0xDFDC1C35`) |
| `printf("%zu\|%d", (size_t)7, 9)` | `zu\|7` | `z` is unknown and echoed with `u`; `%d` gets the 7 meant for `%zu` |

GCC's `-Wformat` checks against the C standard, not against how newlib was configured, so none of
this produces a warning. The same applies to the scanf family. `make -C tests` shows the actual
behaviour in its `info` lines.

What to do:
- print floats as scaled integers, e.g. `printf("%ld.%03ld", v / 1000, v % 1000)`
- print 64-bit values in two halves, e.g. `printf("%08lx%08lx", (unsigned long)(x >> 32), (unsigned long)x)`
- use `%u` with a cast instead of `%zu`: `printf("%lu", (unsigned long)size)`
- or enable the options above and rebuild, if the larger printf (float support pulls in the
  soft-float conversion code) fits the target

### C99 math in C++ `std::`

The build log contains about 120 `[ERROR]` lines (123 with GCC 16.2.0) like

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

## Manual build order (reference)

`docs/manual-build-order.sh` shows the build sequence crosstool-NG runs underneath
(binutils → core gcc → newlib → final gcc → gdb) as plain configure/make steps.
It is for reading, not part of the build. The older Vagrant and `virt/` Docker builds
(GCC 11.2) are kept in the tag `legacy-gcc11-vagrant`.
