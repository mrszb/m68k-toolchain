# m68k-toolchain

A bare-metal Motorola 68k C and C++ cross-toolchain, configured
for the CPU32 architecture and built using crosstool-NG.

The toolchain supports native Linux/WSL builds and a multi-stage
Docker build.

## Toolchain components

| Component | Version |
|---|---|
| GCC | 16.2.0 |
| GNU binutils | 2.47 |
| Newlib | 4.6.0.20260123 |
| crosstool-NG | 1.29.0.43_f2fa51d |
| Languages | C and C++ |
| C++23 standard library modules | `std` and `std.compat` |

Both native and Docker builds use the same crosstool-NG revision:

```
f2fa51d9dbc47b5c1b8191af4eab003265c2812d
```

Both builds also use the same toolchain configuration and local
GCC patches.

## Native Cross (Debian / Ubuntu / Fedora / WSL)

```sh
./m68k_cross_on_debian.sh
```

The script:

- installs the build dependencies with `apt-get` or `dnf`
  (uses `sudo` only for missing packages)
- clones and builds
  [crosstool-NG](https://github.com/crosstool-ng/crosstool-ng)
  at the pinned revision into `.crosstool/`
- builds the toolchain from `ct-ng-m68k-config.txt`
  in `.crosschainbuild/`
- applies the version-specific local patches from `patches/`
- installs the toolchain and updates the installation symlink

### Naming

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
m68k-elf-gcc -mcpu=cpu32 -O2 -c test.c
```

Older builds used the `m68k-unknown-elf` target name.

The current naming comes from these settings in
`ct-ng-m68k-config.txt`:

```
CT_OMIT_TARGET_VENDOR=y
CT_TARGET_VENDOR=""
CT_ARCH_CPU="cpu32"
CT_PREFIX_DIR="${CT_PREFIX:-${HOME}/x-tools}/m68k-elf-gcc-${CT_GCC_VERSION}-x64-linux"
```

`CT_TARGET_VENDOR=""` alone is not enough: crosstool-NG
canonicalises the tuple with `config.sub`, which puts `unknown`
back unless `CT_OMIT_TARGET_VENDOR=y` is set.

The target name identifies the architecture and ELF target
environment. It does not encode every property of the ABI.

### Build notes

- The script unsets `LD_LIBRARY_PATH` because crosstool-NG
  refuses to run with it set.
- Native and Docker builds pin the same crosstool-NG revision
  by default.
- A different revision can be selected using `CT_NG_VERSION`
  in the native build or the corresponding Docker build argument.
- A new GCC version installs into its own folder; older
  installations remain until removed.
- The installed toolchain is read-only (`CT_PREFIX_DIR_RO`).
  Use `chmod -R u+w` before deleting an old installation by hand.
- Create `~/src` to cache downloaded source tarballs between
  native builds.
- Local GCC patches are selected according to the GCC version.
  Review them when upgrading GCC.

A measured clean native build on a Ryzen 9 5900X under WSL
took approximately 16 minutes, using 25 parallel make jobs
and cached source tarballs.

Build times depend on the host, available memory, source cache
and parallelism.

## Target architecture and ABI

The toolchain is configured for bare-metal CPU32 processors,
including the CPU32-based MC683xx family.

| Property | Configuration |
|---|---|
| Target | `m68k-elf` |
| Default CPU | CPU32 |
| Object format | ELF32 |
| Byte order | Big-endian |
| Data model | ILP32 |
| Default fundamental type alignment | Up to 2 bytes |
| Floating-point arithmetic | Software floating point |
| Thread model | Single |
| Shared libraries | Disabled |
| Multilib | Disabled |
| Operating system | None (bare metal) |

### Fundamental data types

The following sizes and alignments were measured using
GCC 16.2.0 with `-mcpu=cpu32`.

| Type | Size (bytes) | Alignment (bytes) |
|---|---:|---:|
| `char` | 1 | 1 |
| `short` | 2 | 2 |
| `int` | 4 | 2 |
| `long` | 4 | 2 |
| `long long` | 8 | 2 |
| Pointer | 4 | 2 |
| `float` | 4 | 2 |
| `double` | 8 | 2 |
| `long double` | 12 | 2 |
| `size_t` | 4 | — |
| `ptrdiff_t` | 4 | — |

`long double` uses the Motorola extended-precision format:
80-bit extended precision with a 64-bit significand,
stored in a 12-byte object. It is not equivalent to `double`.

Software floating-point arithmetic is provided by libgcc.
For example, addition uses `__addsf3`, `__adddf3` and
`__addxf3` for the three floating-point types.

### Calling conventions

Compiler-generated assembly confirms the following conventions
for the functions examined:

- ordinary integer arguments are passed on the stack
- 32-bit integer and pointer results are returned in `D0`
- 64-bit integer results are returned in `D0:D1`,
  with the high word in `D0`
- a tested eight-byte structure is returned in `D0:D1`
- extended-precision results use caller-provided storage,
  whose address is passed in `A0`

These observations describe the tested compiler configuration,
not a complete formal m68k ABI specification.

### ABI compatibility

The runtime libraries are built for the default CPU32 ABI.

Avoid changing ABI-sensitive compiler options when linking
against these libraries:

| Option | Effect |
|---|---|
| `-malign-int` | Changes alignment and structure layout |
| `-mshort` | Changes `int` from 32 bits to 16 bits |
| `-mrtd` | Changes the calling convention |
| `-mhard-float` | Selects hardware floating-point conventions |
| `-m68881` | Enables hardware floating-point support |

For example:

```c
struct example {
    char a;
    int b;
    char c;
};
```

Measured layouts:

| Configuration | Size | Alignment | Member offsets |
|---|---:|---:|---|
| Default | 8 | 2 | 0, 2, 6 |
| `-malign-int` | 12 | 4 | 0, 4, 8 |
| `-mshort` | 6 | 2 | 0, 2, 4 |

Because multilib is disabled, the compiler does not provide
automatically selected alternative runtime libraries for these
ABI variants.

GCC can generate code for other m68k processors using `-mcpu=`,
but this does not guarantee compatibility with the supplied
CPU32 runtime libraries.

## Docker (multi-stage, Linux amd64)

The `Dockerfile` builds the same toolchain configuration
for an x86-64 Linux host.

The build has four stages:

| Stage | Purpose |
|---|---|
| `crosstool-ng` | Debian trixie, build dependencies and pinned crosstool-NG |
| `build` | Cross-toolchain compilation and installation |
| `test` | Optional CPU32 and C/C++ regression tests |
| Final runtime | Debian slim, make and the installed toolchain |

The toolchain is installed in `/home/x-tools/m68k-elf`.

Downloaded source tarballs are retained in a Docker build cache.
The final runtime image does not include the compiler build
environment or the regression test emulator.

### Build

```sh
docker build -t m68kcross .
```

### Use

Interactive shell with the current directory mounted:

```sh
docker run -it --rm -v "$PWD":/src m68kcross
```

Build a project using its Makefile:

```sh
docker run --rm -v "$PWD":/src m68kcross make
```

`CC`, `CXX` and `PATH` are configured for the cross-toolchain.

### Quick compiler test

Compile a small function from standard input and disassemble it:

```sh
echo 'int add(int a, int b) { return a + b; }' |
    docker run --rm -i m68kcross sh -c \
    "m68k-elf-gcc --version | head -1 &&
     m68k-elf-gcc -O2 -x c -c - -o /tmp/t.o &&
     m68k-elf-objdump -d /tmp/t.o"
```

This only compiles an object file. Linking a bare-metal
application requires suitable startup code and a linker script.

### Docker notes

The container runs as root by default, so files created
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

Measured build results on a Ryzen 9 5900X with Docker Desktop
and cached source tarballs:

| Build | Elapsed time |
|---|---:|
| Docker test stage | 10 min 22 sec |
| Docker runtime image | 10 min 15 sec |

The measured final runtime image size is approximately 282 MB.

## C++23 standard library modules

The toolchain supports the C++23 standard library named modules:

```cpp
import std;
```

and:

```cpp
import std.compat;
```

A local GCC patch makes the module exports consistent with
the mathematical functions available in the configured
libstdc++ headers.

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

### Example: import std.compat

```cpp
import std.compat;

int main()
{
    return ::strlen("CPU32") == 5 &&
           std::strlen("CPU32") == 5 ? 0 : 1;
}
```

`std.compat` provides the standard library module interface
together with supported global C library names.

The availability of individual mathematical functions remains
subject to the underlying newlib and libstdc++ configuration.

### Linking bare-metal C++ applications

The installed `libstdc++.a` contains the standard library
module implementation objects.

Application linking still requires the appropriate:

- board startup code
- linker script
- system call implementations
- C++ runtime initialization and termination support
- exception and unwinding support, where required

See `tests/Makefile`, `tests/crt0.S`, `tests/syscalls.c`
and `tests/test.ld` for the minimal regression environment.

The regression startup code is not intended to provide
a complete production C++ board support package.

## Testing the toolchain

The `tests/` directory checks CPU32 instruction compatibility
and selected C and C++ runtime functionality.

### CPU32 instruction check

`cpu32_check.py` disassembles:

- `libc.a`
- `libm.a`
- `libgcc.a`
- the C regression executable
- both C++23 regression executables

It checks for instructions unsupported by CPU32, including
bit-field operations, CAS, FPU instructions and unsupported
addressing modes.

### Newlib runtime test

`newlib_test.c` performs 60 checks covering stdio, strings,
stdlib, allocation, setjmp/longjmp, ctype, libm and libgcc
64-bit and software floating-point helpers.

It uses its own startup code, system calls and linker script.

### C++23 module tests

| Test | Coverage |
|---|---|
| `std_test.cpp` | `import std`, vector, sorting, strings and mathematics |
| `std_compat_test.cpp` | `import std.compat`, global and `std::` C library names |

The tests generate compiled module interfaces from the
installed module sources, compile and link the applications,
check CPU32 instruction compatibility and execute the
resulting programs.

### Emulator

The programs run bare metal in `m68krun`, a small runner
around the [Musashi](https://github.com/kstenerud/Musashi)
680x0 emulator, pinned to revision `313ebf1`.

Musashi emulates a 68020, not a CPU32. A 68020-only
instruction could execute successfully in the emulator,
which is why the separate static instruction check is needed.

The tests are not a substitute for execution on physical
CPU32 hardware.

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

```sh
docker build --target test .
```

The test stage includes the host tools needed for the
regression suite. It does not increase the final runtime
image size.

### Reference regression results

Measured with GCC 16.2.0, binutils 2.47 and
Newlib 4.6.0.20260123:

| Test | Result | Emulator cycles |
|---|---|---:|
| Newlib | 60 checks, 0 failed | 2,446,133 |
| C++23 std | 0 failures | 46,776 |
| C++23 std.compat | 0 failures | 73,192 |

CPU32 instruction checks:

| Artifact | Instructions checked |
|---|---:|
| `libc.a` | 57,390 |
| `libm.a` | 39,715 |
| `libgcc.a` | 14,700 |
| `newlib_test.elf` | 19,125 |
| `std_test.elf` | 13,099 |
| `std_compat_test.elf` | 7,067 |

All checks passed.

Native and Docker regression builds produced identical
reported executable sizes and emulator cycle counts.

| Executable | Text | Data | BSS | Total |
|---|---:|---:|---:|---:|
| `newlib_test.elf` | 61,134 | 1,728 | 524 | 63,386 |
| `std_test.elf` | 41,320 | 1,376 | 440 | 43,136 |
| `std_compat_test.elf` | 22,472 | 1,368 | 376 | 24,216 |

Sizes are in bytes and exclude debug information from
the reported text/data/BSS totals.

The installed `std.cc`, `std.compat.cc` and target
`c++config.h` files were also verified to have identical
SHA256 checksums in the native and Docker installations.

These results demonstrate consistency of the tested
artifacts, not complete binary reproducibility of the
entire toolchain.

### Board support: system call names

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

The exact services required depend on the application
and library features used.

`libnosys` can supply fallback stubs for compilation
and linking tests, but these stubs are not functional
board implementations.

## Comparing two toolchain builds

`tools/` holds two scripts that check whether two installations of the toolchain contain the
same code, for example a native build and the Docker image, or a build before and after a
rebuild. This catches a build silently damaged by host problems (a flipped bit in one object
file), which the tests can miss.

- `tools/libhash.sh <toolchain-root>`: one hash per installed static library, with debug
  information stripped (`objcopy --strip-debug -D`)
- `tools/libmembers.sh <archive>`: one hash per object file inside one library, plus whether
  that object contains a build path

Plain `sha256sum` of the installed libraries is not useful for this: every library differs
between two builds, because the debug information records the build directory
(`/home/<user>/...` natively, `/home/builder/build/...` in Docker).

Compare all libraries, native against Docker:

```
tools/libhash.sh ~/x-tools/m68k-elf > native-stripped.sha
docker run --rm -v "$PWD":/w:ro m68kcross /w/tools/libhash.sh /home/x-tools/m68k-elf > docker-stripped.sha
diff native-stripped.sha docker-stripped.sha
```

For any library that differs, compare its members:

```
tools/libmembers.sh ~/x-tools/m68k-elf/m68k-elf/lib/libc.a > native-libc.txt
docker run --rm -v "$PWD":/w:ro m68kcross /w/tools/libmembers.sh /home/x-tools/m68k-elf/m68k-elf/lib/libc.a > docker-libc.txt
diff native-libc.txt docker-libc.txt
```

Pass the archive as an absolute path. Both scripts set `LC_ALL=C`, so the two outputs are in
the same order and `diff` shows only real differences.

### Expected result

Measured on 13 December 2026 (GCC 16.2.0, newlib 4.6.0, native build vs Docker image):

- 13 of 15 libraries are identical, including `libgcc.a`, `libm.a`, `libstdc++.a` and `libsupc++.a`
- `libc.a` (and `libg.a`, an identical copy) differ in exactly five members, all from newlib's
  number/text conversion code: `dtoa.o`, `gdtoa-dmisc.o`, `gdtoa-gethex.o`, `mprec.o`,
  `strtodg.o`. Each contains a build path: their shared memory check (`Balloc`) puts the
  source file name (`__FILE__`) into its error message, and that is ordinary data, which
  stripping debug information does not remove.

A difference that matches this list is harmless. Anything else, especially an object without
a build path (`paths=0` on both sides) that still differs, needs investigating: compare the
two object files byte by byte (`cmp -l`) and look at what the differing bytes belong to.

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

### C++23 module export patch

Before the local patch, GCC 16.2.0 attempted to export
unavailable mathematical declarations from the C++23
standard library modules.

The module compilation produced 123 errors, including:

```
error: 'acoshf' has not been declared in 'std'
```

The toolchain build continued, but the affected module
implementation was not built successfully.

The local patch is located at:

```
patches/gcc/16.2.0/0001-libstdcxx-fix-math-module-exports.patch
```

It modifies the shared libstdc++ module export template:

```
libstdc++-v3/src/c++23/std-clib.cc.in
```

The patch:

- guards affected C99 mathematical exports using
  `_GLIBCXX_USE_C99_MATH_FUNCS`
- guards individual mathematical declarations using
  their corresponding libstdc++ availability macros
- guards `float_t` and `double_t` consistently with
  their declarations in `<cmath>`
- applies to both `std` and `std.compat`

The patch does not add mathematical implementations,
change floating-point precision or modify the target ABI.

It makes the module export lists consistent with the
configured libstdc++ declarations.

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

Complete C99 mathematical support is a separate
Newlib/libstdc++ improvement and is not provided by
this patch.

## Manual build order (reference)

`docs/manual-build-order.sh` shows the build sequence
crosstool-NG runs underneath:

```
binutils -> core GCC -> Newlib -> final GCC -> GDB
```

It is for reading, not part of the build.

The older Vagrant and `virt/` Docker builds (GCC 11.2)
are kept in the tag `legacy-gcc11-vagrant`.
