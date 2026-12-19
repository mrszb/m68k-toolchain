# m68k-toolchain

A bare-metal Motorola 68k C and C++ cross-toolchain, configured
for the CPU32 architecture and built using crosstool-NG.

The toolchain supports native Linux/WSL builds and a multi-stage
Docker build. A Compiler Explorer image lets you try it in a browser.

More detail lives in `docs/`:

- [docs/ABI.md](docs/ABI.md): data types, calling conventions, ABI-sensitive options
- [docs/VALIDATION.md](docs/VALIDATION.md): reference test results, image sizes, comparing builds
- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md): build internals, the GCC patch, updating components

## Quick start

Native (Debian / Ubuntu / Fedora / WSL):

```sh
./m68k_cross_on_debian.sh
export PATH="$HOME/x-tools/m68k-elf/bin:$PATH"
echo 'int add(int a, int b) { return a + b; }' | m68k-elf-gcc -mcpu=cpu32 -O2 -x c -c - -o add.o
```

Docker (Linux amd64, BuildKit):

```sh
docker build --target runtime -t m68k-toolchain:runtime .
docker run -it --rm -v "$PWD":/src m68k-toolchain:runtime
```

Compiler Explorer in the browser:

```sh
docker build --target explorer -t m68k-toolchain:explorer .
docker run --rm -p 127.0.0.1:10240:10240 m68k-toolchain:explorer
```

Then open <http://localhost:10240/>.

Compiling is the easy part. To link and run a program you need startup
code, a linker script and system calls: see
[Writing bare-metal programs](#writing-bare-metal-programs).

## Toolchain summary

| Component | Version |
|---|---|
| GCC | 16.2.0 |
| GNU binutils | 2.47 |
| Newlib | 4.6.0.20260123 |
| crosstool-NG | 1.29.0.43_f2fa51d |
| Languages | C and C++ |
| C++23 standard library modules | `std` and `std.compat` |

Native and Docker builds use the same pinned crosstool-NG revision,
toolchain configuration and local GCC patches
(see [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#crosstool-ng-pin)).

### Target

The toolchain targets bare-metal CPU32 processors, including CPU32-based
members of the MC683xx family. Other MC683xx processors can use different
cores. Check the processor's instruction set before using these libraries.

| Property | Configuration |
|---|---|
| Target | `m68k-elf`, default CPU `cpu32` |
| Format | ELF32, big-endian, ILP32 |
| Floating point | Software (libgcc) |
| Threads / shared libraries / multilib | Single / disabled / disabled |
| Operating system | None (bare metal) |

The runtime libraries exist in one variant only, built for the default CPU32
ABI. Keep `-mcpu=cpu32` when compiling and linking, and don't use
ABI-changing options such as `-malign-int`, `-mshort`, `-mrtd`,
`-mhard-float` or `-m68881`. Type sizes, calling conventions and measured
structure layouts are in [docs/ABI.md](docs/ABI.md).

## Native install

```sh
./m68k_cross_on_debian.sh
```

The script:

- installs the build dependencies with `apt-get` or `dnf`
  (uses `sudo` only for missing packages; on Fedora the check is
  `rpm -q --whatprovides`, so `wget` provided by `wget2-wget` counts)
- clones and builds
  [crosstool-NG](https://github.com/crosstool-ng/crosstool-ng)
  at the pinned revision into `.crosstool/`
- builds the toolchain from `ct-ng-m68k-config.txt`
  in `.crosschainbuild/`
- applies the version-specific local patches from `patches/`
- installs the toolchain and updates the installation symlink

### Names and install location

- target tuple: `m68k-elf` (vendor omitted)
- compiler tools: `m68k-elf-gcc`, `m68k-elf-g++`,
  `m68k-elf-as`, `m68k-elf-ld`, `m68k-elf-objdump`, ...
- default CPU: `cpu32`
- install folder:
  `~/x-tools/m68k-elf-gcc-<gcc version>-x64-linux`
- stable symlink: `~/x-tools/m68k-elf`

Example installation:

```
~/x-tools/
├── m68k-elf -> m68k-elf-gcc-16.2.0-x64-linux
└── m68k-elf-gcc-16.2.0-x64-linux/
    └── bin/m68k-elf-gcc ...
```

Use the toolchain through the symlink, so the PATH does not
change when GCC is updated:

```sh
export PATH="$HOME/x-tools/m68k-elf/bin:$PATH"

m68k-elf-gcc --version
echo 'int add(int a, int b) { return a + b; }' | m68k-elf-gcc -mcpu=cpu32 -O2 -x c -c - -o add.o
```

Older builds used the `m68k-unknown-elf` target name. How the vendor is
omitted is explained in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#naming-internals).

### Build notes

- The script unsets `LD_LIBRARY_PATH` because crosstool-NG
  refuses to run with it set.
- A new GCC version installs into its own folder; older
  installations remain until removed.
- The installed toolchain is read-only (`CT_PREFIX_DIR_RO`).
  Use `chmod -R u+w` before deleting an old installation by hand.
- Create `~/src` to cache downloaded source tarballs between
  native builds.
- Host tools (GMP, MPFR, MPC, ISL, zlib, and the host side of
  binutils and GCC) are compiled with `-std=gnu17`
  (`CT_EXTRA_CFLAGS_FOR_BUILD` / `CT_EXTRA_CFLAGS_FOR_HOST`).
  GCC 15 and newer default to C23, and GMP 6.2.1's `configure`
  then fails with "could not find a working compiler" (its test
  programs call a `()` function with arguments). The flag has no
  effect on code built for the m68k target, and is harmless on
  GCC 14 (Debian trixie, the Docker image).
- Where `wget` is GNU Wget2 (Fedora 40 and newer), the script
  switches crosstool-NG's download agent to curl in
  `.crosschainbuild/.config`: Wget2 rejects `--passive-ftp` from
  `CT_DOWNLOAD_WGET_OPTIONS`, so every download fails at once.
  Hosts with GNU Wget 1.x (Debian, Ubuntu, the Docker image) keep
  using wget.

A measured clean native build on a Ryzen 9 5900X under WSL
took approximately 16 minutes, using 25 parallel make jobs
and cached source tarballs.

Build times depend on the host, available memory, source cache
and parallelism.

## Docker images

The validated images are local builds. They have not been published to a
public registry. Build the images you need before running the examples.

All images share the native CPU32 configuration, patches and
component versions. The compiler prefix is `/home/x-tools/m68k-elf`.
BuildKit can reuse the compiler build across targets and caches downloaded
source archives between builds.

| Image | Contents and default command |
|---|---|
| `m68k-toolchain:runtime` | Debian slim, make, cross-compiler, binutils, target headers and libraries. Opens Bash in `/src`. |
| `m68k-toolchain:emulator` | Runtime plus Musashi, CPU32 checker, startup and syscall objects, linker script and module build rules. Opens Bash in `/src`. |
| `m68k-toolchain:test` | Full compiler build tree, host development tools, comparison scripts in `/home/builder/tools` and regression suite. Runs `make check` as `builder` in `/home/builder/tests`. |
| `m68k-toolchain:explorer` | Emulator plus Node.js and Compiler Explorer. Serves the site on port 10240. See [Compiler Explorer](#compiler-explorer). |

### Build

From the repository root on Linux amd64 with BuildKit enabled, choose
the targets you need. Omitting `--target` selects `runtime`.

```sh
docker build --target runtime -t m68k-toolchain:runtime .
docker build --target emulator -t m68k-toolchain:emulator .
docker build --target test -t m68k-toolchain:test .
docker build --target explorer -t m68k-toolchain:explorer .
```

Only `test` runs the full regression suite during the build. Both
`emulator` and `test` require access to GitHub for the first Musashi
checkout. Neither slim image contains the compiler build tree.

### Release tags

| Standard tag | Version-specific tag |
|---|---|
| `m68k-toolchain:runtime` | `m68k-toolchain:16.2.0-cpu32-runtime` |
| `m68k-toolchain:emulator` | `m68k-toolchain:16.2.0-cpu32-emulator` |
| `m68k-toolchain:test` | `m68k-toolchain:16.2.0-cpu32-test` |

`explorer` has no version-specific tag; it is browser-tested but not regression-validated.

Measured image sizes are in [docs/VALIDATION.md](docs/VALIDATION.md#docker-image-sizes).

After building and validating the standard tags locally, use the matching
commands below to assign version-specific aliases. Each command points
the destination tag at the source image, replacing any previous mapping.

```sh
docker tag m68k-toolchain:runtime m68k-toolchain:16.2.0-cpu32-runtime
docker tag m68k-toolchain:emulator m68k-toolchain:16.2.0-cpu32-emulator
docker tag m68k-toolchain:test m68k-toolchain:16.2.0-cpu32-test
```

Building with `-t m68k-toolchain:<role>` moves that tag to the new image
even before you have tested it. When validated images already exist,
build to a `-candidate` tag instead, test it, and only then point the
standard tag at it:

```sh
docker build --target test -t m68k-toolchain:test-candidate .
docker tag m68k-toolchain:test-candidate m68k-toolchain:test
```

### Use

Interactive shell with the current directory mounted:

```sh
docker run -it --rm -v "$PWD":/src m68k-toolchain:runtime
```

Build a project using its Makefile:

```sh
docker run --rm -v "$PWD":/src m68k-toolchain:runtime make
```

`CC`, `CXX` and `PATH` are configured for the cross-toolchain.

Compile a small function from standard input and disassemble it:

```sh
echo 'int add(int a, int b) { return a + b; }' |
    docker run --rm -i m68k-toolchain:runtime sh -c \
    "m68k-elf-gcc --version | head -1 &&
     m68k-elf-gcc -O2 -x c -c - -o /tmp/t.o &&
     m68k-elf-objdump -d /tmp/t.o"
```

This only compiles an object file. Linking needs a board support package:
see [Writing bare-metal programs](#writing-bare-metal-programs).

### Run a C++23 application in Musashi

The emulator image includes a minimal board support package in
`$M68K_BSP`. Run this from the repository root to use the existing
`std.compat` example. The temporary directory keeps generated files off the host.

```sh
docker run --rm -v "$PWD":/src:ro m68k-toolchain:emulator sh -ec '
    cd "$(mktemp -d)"
    flags="-mcpu=cpu32 -O2 -std=gnu++23 -fmodules"
    make -f "$M68K_BSP/Makefile" modules CXXBUILD=. CXXFLAGS="$flags"
    "$CXX" $flags -nostdlib -T "$M68K_BSP/test.ld" \
        -Wl,--gc-sections -Wl,--no-warn-rwx-segments \
        "$M68K_BSP/crt0.o" /src/tests/std_compat_test.cpp "$M68K_BSP/syscalls.o" \
        -Wl,--start-group -lstdc++ -lm -lc -lgcc -Wl,--end-group -o app.elf
    cpu32_check.py app.elf
    m68k-elf-objcopy -O binary app.elf app.bin
    m68krun app.bin
'
```

The `modules` target uses the installed compiler to generate both
interfaces in `./gcm.cache`. For persistent builds, work in a writable
mounted directory and regenerate the cache when flags or compilers change.
The packaged Makefile is for the `modules` target here. Use the test image
for the full suite. Musashi emulates a 68020, so check the ELF for CPU32
instructions before running the flat binary
(see [Musashi is a 68020](#musashi-is-a-68020)).

### Troubleshooting

The runtime and emulator containers run as root by default, so files created
in `/src` may be owned by root on a Linux host.

Use the following option to retain your own ownership:

```sh
--user "$(id -u):$(id -g)"
```

If `docker build` fails with:

```
stat ~/.docker/buildx/instances: permission denied
```

check whether the buildx directory is incorrectly owned
by root. If so:

```sh
sudo chown -R "$USER" ~/.docker/buildx
```

## Compiler Explorer

The `explorer` image runs a local [Compiler Explorer](https://github.com/compiler-explorer/compiler-explorer)
(the open-source site behind godbolt.org) with this toolchain, for C and C++. Type code in the
browser and see the CPU32 assembly, the disassembled object code, and the program's output when
it runs in the `m68krun` emulator.

```sh
docker build --target explorer -t m68k-toolchain:explorer .
docker run --rm -p 127.0.0.1:10240:10240 m68k-toolchain:explorer
```

Then open <http://localhost:10240/>. Startup takes a few seconds.

Publish the port on `127.0.0.1` as above. The instance has no sandbox: it compiles whatever is
submitted, with any compiler options, and runs the result. That is fine on your own machine but
not on a network others can reach.

### What it shows

| View | How it is produced |
|---|---|
| Assembly (default) | `m68k-elf-gcc -mcpu=cpu32 -S`, GCC's Motorola-style syntax |
| Compile to binary object | `-c`, then `m68k-elf-objdump` (GNU objdump prints m68k in MIT syntax: `movel %sp@(4),%d0`) |
| Execute the code | linked for the emulator board and run in `m68krun` |

Compiler options typed in the browser are added after `-mcpu=cpu32`. The compiler is labelled
with the installed GCC version.

### Running programs

When Compiler Explorer links a program (to execute it), `m68k-ce-gcc`/`m68k-ce-g++` add the
emulator board support from `$M68K_BSP` (described in
[Writing bare-metal programs](#writing-bare-metal-programs)) and
`-lm -lc -lgcc` (plus `-lstdc++` for C++). `m68k-ce-run` then

1. checks the program with `cpu32_check.py` and prints a warning on stderr if it contains
   instructions the CPU32 cannot execute. The emulator is a 68020 and would run them anyway;
   a real MC68332/MC68340 would trap. Try it with `-m68020` and a bit-field operation.
2. converts it to a flat binary and runs it in `m68krun`.

Output written with `printf`/`puts`/`write` appears as the program's output. There is no input
(reads return end of file). The exit status is shown as usual; `m68krun` adds 124 for the cycle
limit (200 million cycles, about 12 s of a real 16.78 MHz MC68340) and 125 for a CPU exception.

The [known limitations](#known-limitations) apply here as well, and so do the
[C++ runtime notes](#c-runtime): use `-fno-exceptions` for code that would throw.

### Files

| File | Purpose |
|---|---|
| `explorer/m68k-ce-cc` | compiler wrapper, installed as `m68k-ce-gcc` and `m68k-ce-g++` |
| `explorer/m68k-ce-run` | execution wrapper: CPU32 check, `objcopy`, `m68krun` |
| `explorer/c.local.properties`, `explorer/c++.local.properties` | the compilers Compiler Explorer offers |
| `explorer/compiler-explorer.local.properties` | site settings |

Compiler Explorer starts execution wrappers with a minimal environment, so `m68k-ce-run` sets
its own `PATH`. To update the pinned Compiler Explorer version, see
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#updating-compiler-explorer).

## Writing bare-metal programs

The compiler can build object files on its own. Linking an application also
requires the appropriate:

- board startup code
- linker script
- system call implementations
- C++ runtime initialization and termination support
- exception and unwinding support, where required

The exact services required depend on the application
and library features used.

### The minimal board support package in tests/

`tests/` contains a minimal board support package for the emulator, used by
the regression suite, the emulator image and Compiler Explorer:

| File | Role |
|---|---|
| `tests/crt0.S` | Vector table and stack, clears BSS, calls `__libc_init_array` (constructors), `main` and then `exit` |
| `tests/test.ld` | Linker script: 1 MiB RAM at address 0, `.init_array`/`.fini_array` collected for constructors and destructors |
| `tests/syscalls.c` | `write`, `read`, `sbrk`, `close`, `fstat`, `isatty`, `lseek`, `_exit`, `getpid` and `kill`, writing to the emulator's console |
| `tests/Makefile` | Build rules, including the `modules` target for C++23 module interfaces |

The emulator image installs the compiled `crt0.o` and `syscalls.o`, `test.ld`
and the Makefile in `$M68K_BSP` (`/opt/m68k/emulator`). A link looks like this:

```sh
m68k-elf-g++ -mcpu=cpu32 -nostdlib -T "$M68K_BSP/test.ld" \
    -Wl,--gc-sections -Wl,--no-warn-rwx-segments \
    "$M68K_BSP/crt0.o" main.o "$M68K_BSP/syscalls.o" \
    -Wl,--start-group -lstdc++ -lm -lc -lgcc -Wl,--end-group -o app.elf
```

For C, use `m68k-elf-gcc` and leave out `-lstdc++`. `tests/Makefile` and
[Run a C++23 application in Musashi](#run-a-c23-application-in-musashi)
show complete builds.

The startup code, syscalls and 1 MiB RAM layout are specific to this
emulator, and the regression startup code is not intended to provide a
complete production C++ board support package. On real hardware, write
your own versions of these files for your board's memory map and devices.

### System call names

`tests/syscalls.c` is a minimal example of the functions
Newlib needs from a board:

`write`, `read`, `sbrk`, `close`, `fstat`, `isatty`,
`lseek`, `_exit`, `getpid` and `kill`.

On m68k, Newlib's reentrant wrappers (`_write_r`,
`_sbrk_r`, ...) may call the plain Unix names rather
than the underscored names used on many other targets.

The m68k port uses `MISSING_SYSCALL_NAMES` for the
plain-name convention.

A board support file providing only the underscored
names can fail to link with errors such as:

```
libc.a(libc_a-writer.o): in function '_write_r':
undefined reference to 'write'
```

`tests/syscalls.c` defines both naming conventions
using aliases. `_exit` retains its underscored name.

`libnosys` can supply fallback stubs for compilation
and linking tests, but these stubs are not functional
board implementations.

### C++ runtime

The installed `libstdc++.a` contains the standard library
module implementation objects (see [C++23 standard library modules](#c23-standard-library-modules)).

`crt0.S` runs static constructors through `__libc_init_array`. C++ exceptions
are not set up in the emulator's linker script (`test.ld` discards
`.eh_frame`), so use `-fno-exceptions` for code that would throw.

## C++23 standard library modules

The toolchain supports the C++23 standard library named modules:

```cpp
import std;
```

and:

```cpp
import std.compat;
```

`std.compat` provides the standard library module interface
together with supported global C library names, so both `::strlen`
and `std::strlen` are available. `tests/std_compat_test.cpp` is a
complete example.

A local GCC patch makes the module exports consistent with
the mathematical functions available in the configured
libstdc++ headers (see [C99 math in C++ std::](#c99-math-in-c-std)).

The installed module source files are provided by libstdc++.
Compiled module interfaces must be generated for the compiler
and build configuration used by the application.

### Build the compiled module interfaces

Run these commands in a project build directory with
`m68k-elf-g++` on PATH:

```sh
mkdir -p build
cd build

LIBDIR=$(dirname "$(m68k-elf-g++ -mcpu=cpu32 -print-file-name=libstdc++.a)")
MODULE_DIR="$LIBDIR/../include/c++/$(m68k-elf-g++ -dumpversion)/bits"

m68k-elf-g++ -mcpu=cpu32 -std=gnu++23 -O2 -fmodules \
    -fmodule-only -c "$MODULE_DIR/std.cc"

m68k-elf-g++ -mcpu=cpu32 -std=gnu++23 -O2 -fmodules \
    -fmodule-only -c "$MODULE_DIR/std.compat.cc"
```

This generates:

```
gcm.cache/
├── std.gcm
└── std.compat.gcm
```

Build `std` before `std.compat`, because `std.compat`
depends on `std`.

The compiled module interfaces are compiler-specific build
artifacts. Regenerate them when changing the compiler,
standard library or relevant compiler options.

### Example: import std

Save the following as `example.cpp` in the build directory:

```cpp
import std;

int main()
{
    std::vector<int> values{3, 1, 2};
    std::sort(values.begin(), values.end());

    return values.front() == 1 ? 0 : 1;
}
```

Compile:

```sh
m68k-elf-g++ -mcpu=cpu32 -std=gnu++23 -O2 -fmodules \
    -c example.cpp -o example.o
```

To link it, see [Writing bare-metal programs](#writing-bare-metal-programs).

## Known limitations

### printf/scanf: no %f, %lld or C99 formats

Newlib is built without these optional parts of formatted
I/O to keep printf small:

```
# CT_LIBC_NEWLIB_IO_FLOAT is not set     %f %e %g
# CT_LIBC_NEWLIB_IO_LL is not set        %lld %llu %llx
# CT_LIBC_NEWLIB_IO_C99FMT is not set    %zu %jd %td %hhd %a ...
```

An unsupported conversion can leave its argument, or
part of it, unread. Subsequent conversions in the same
call may therefore read incorrect arguments.

Measured examples:

| Call | Output | Explanation |
|---|---|---|
| `printf("%f\|%d", 1.5, 9)` | `f\|1073217536` | `%d` reads the high word of the double |
| `printf("%lld\|%d", 12345678901LL, 9)` | `2\|-539222987` | The two conversions read separate 32-bit words |
| `printf("%zu\|%d", (size_t)7, 9)` | `zu\|7` | `%d` reads the argument intended for `%zu` |

GCC's `-Wformat` checks the language-standard format
rules, not the selected Newlib configuration.

The regression suite reports the actual behaviour
in its informational output.

Possible workarounds:

- format floating-point values using scaled integers
- print 64-bit unsigned values in two hexadecimal halves:

  ```c
  printf("%08lx%08lx",
         (unsigned long)(x >> 32),
         (unsigned long)x);
  ```

- use a supported format and matching cast instead of `%zu`:

  ```c
  printf("%lu", (unsigned long)size);
  ```

- enable the relevant Newlib options and rebuild if
  the additional code size is acceptable

### C99 math in C++ std::

The CPU32 Newlib configuration has incomplete support
for extended-precision mathematical functions.

On m68k, `long double` is distinct from `double`.
Many of the corresponding `long double` functions
are unavailable in the configured Newlib headers
and libraries.

Libstdc++ performs an all-or-nothing configuration
test for a group of C99 mathematical functions.

When the required declarations are missing, the test
fails and `_GLIBCXX_USE_C99_MATH_FUNCS` is not defined.

Consequently, a number of C99 functions are unavailable
in `std::`, including some float and double functions
that Newlib provides in the global C namespace.

This limitation was also present in earlier toolchain
versions.

Without a local patch, GCC 16.2.0 also failed to build the C++23
standard library modules, because they exported these unavailable
functions. The patch guards those exports so `import std` and
`import std.compat` work. It does not add any mathematical functions
(details in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#gcc-module-export-patch)).

Current availability:

| Usage | Supported |
|---|---|
| C `<math.h>` functions provided by Newlib | Yes |
| C++ global C names such as `::roundf` | Yes, with appropriate headers |
| `std::sqrt` and `std::sin` | Yes, tested |
| Affected C99 names such as `std::roundf` and `std::fma` | No |
| C++23 `import std;` | Yes, tested |
| C++23 `import std.compat;` | Yes, tested |

For affected functions available in Newlib, use the
global C declarations from `<math.h>` where appropriate.

The availability of individual mathematical functions remains
subject to the underlying newlib and libstdc++ configuration.

### Musashi is a 68020

The test programs run bare metal in `m68krun`, a small runner
around the [Musashi](https://github.com/kstenerud/Musashi)
680x0 emulator, pinned to revision `313ebf1`.

Musashi emulates a 68020, not a CPU32. A 68020-only
instruction could execute successfully in the emulator,
which is why the separate static instruction check is needed.

The tests are not a substitute for execution on physical
CPU32 hardware.

## Testing

The `tests/` directory checks CPU32 instruction compatibility
and selected C and C++ runtime functionality.

- **CPU32 instruction check:** `cpu32_check.py` disassembles `libc.a`,
  `libm.a`, `libgcc.a`, the C regression executable and both C++23
  regression executables. It checks for instructions unsupported by CPU32,
  including bit-field operations, CAS, FPU instructions and unsupported
  addressing modes.
- **Newlib runtime test:** `newlib_test.c` performs 60 checks covering
  stdio, strings, stdlib, allocation, setjmp/longjmp, ctype, libm and
  libgcc 64-bit and software floating-point helpers.
- **C++23 module tests:** the tests generate compiled module interfaces
  from the installed module sources, compile and link the applications,
  check CPU32 instruction compatibility and execute the resulting programs.

| Test | Coverage |
|---|---|
| `std_test.cpp` | `import std`, vector, sorting, strings and mathematics |
| `std_compat_test.cpp` | `import std.compat`, global and `std::` C library names |

The programs run in the Musashi emulator with the
[minimal board support package](#the-minimal-board-support-package-in-tests).
Because Musashi is a 68020, the static instruction check is what proves
CPU32 compatibility (see [Musashi is a 68020](#musashi-is-a-68020)).

### Run tests natively

Requirements: the cross-toolchain on PATH, a host C compiler,
Python 3, make and git.

```sh
export PATH="$HOME/x-tools/m68k-elf/bin:$PATH"

make -C tests clean
make -C tests check
```

The first run clones Musashi into `tests/musashi`.

Available targets:

| Target | Purpose |
|---|---|
| `check` | Complete regression suite |
| `cpu32` | C runtime libraries and C executable instruction check |
| `run` | Execute the Newlib regression |
| `modules` | Generate C++23 compiled module interfaces |
| `cxx23-build` | Build both C++23 executables |
| `cxx23-cpu32` | Check C++23 executable instructions |
| `cxx23-run` | Execute both C++23 programs |
| `cxx23` | Complete C++23 regression |
| `clean` | Remove generated test files |
| `distclean` | Also remove the Musashi checkout |

An alternative compiler prefix can be supplied:

```sh
make -C tests CROSS_COMPILE="$HOME/x-tools/m68k-elf/bin/m68k-elf-" check
```

Clean the test build when changing the toolchain or
compiler options.

### Run tests in Docker

After building the test image, rerun the suite or force a fresh
compilation inside a disposable container. The second command also
regenerates both module interfaces using the installed compiler.

```sh
docker run --rm m68k-toolchain:test
docker run --rm m68k-toolchain:test sh -ec 'make clean && make check'
```

### Results

Reference results (cycle counts, instruction counts, executable sizes),
native-versus-Docker comparisons and the tools for comparing two toolchain
builds are in [docs/VALIDATION.md](docs/VALIDATION.md).
