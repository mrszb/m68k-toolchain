# Validation results

Reference results for the GCC 16.2.0 CPU32 toolchain, and how to compare
two toolchain builds. To run the tests yourself, see
[Testing](../README.md#testing) in the README.

## Regression reference results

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

With matching regression flags, the native build and the Docker test
and emulator images produced identical SHA-256 hashes for all three
flat firmware binaries. This result applies to those binaries. It does
not establish bit-for-bit reproducibility of the entire toolchain or images.

## Docker image sizes

| Standard tag | Version-specific tag | Measured size |
|---|---|---:|
| `m68k-toolchain:runtime` | `m68k-toolchain:16.2.0-cpu32-runtime` | 281.52 MB |
| `m68k-toolchain:emulator` | `m68k-toolchain:16.2.0-cpu32-emulator` | 300.76 MB |
| `m68k-toolchain:test` | `m68k-toolchain:16.2.0-cpu32-test` | 9.71 GB |

These are Docker's reported image sizes on 13 December 2026 in decimal
units. Shared layers affect total disk usage. Changes to the base image
or installed packages can change the sizes of future builds.

## MPFR version

The saved configuration selects the MPFR 4.2 series and records 4.2.1.
For this selection, the pinned crosstool-NG Kconfig defaults to 4.2.2.
The upgraded native configuration and both validated build logs show
MPFR 4.2.2. Check the effective versions after `ct-ng upgradeconfig`
when comparing builds.

## Comparing two toolchain builds

`tools/` provides two scripts for comparing installed static libraries
across builds. They can reveal changes outside the regression suite's
coverage. Both report the first 16 hexadecimal digits of SHA-256 hashes.

- `tools/libhash.sh <toolchain-root>`: one hash per installed static library, with debug
  information stripped (`objcopy --strip-debug -D`)
- `tools/libmembers.sh <archive>`: one hash per debug-stripped member and
  a count of lines containing `/home/` or `/build/` in that member

Raw archive hashes can differ because debug information records the build directory
(`/home/<user>/...` natively, `/home/builder/build/...` in Docker).

Compare all libraries, native against Docker:

```
tools/libhash.sh ~/x-tools/m68k-elf > native-stripped.sha
docker run --rm -v "$PWD":/w:ro m68k-toolchain:runtime /w/tools/libhash.sh /home/x-tools/m68k-elf > docker-stripped.sha
diff native-stripped.sha docker-stripped.sha
```

For any library that differs, compare its members:

```
tools/libmembers.sh ~/x-tools/m68k-elf/m68k-elf/lib/libc.a > native-libc.txt
docker run --rm -v "$PWD":/w:ro m68k-toolchain:runtime /w/tools/libmembers.sh /home/x-tools/m68k-elf/m68k-elf/lib/libc.a > docker-libc.txt
diff native-libc.txt docker-libc.txt
```

Pass the archive as an absolute path. Both scripts set `LC_ALL=C`, so the two outputs are in
the same order and `diff` shows only real differences.

### Validated comparison results

On 13 December 2026, the native and Docker builds with GCC 16.2.0 and
Newlib 4.6.0.20260123 produced matching normalized hashes for 13 of 15
archives, including `libgcc.a`, `libm.a`, `libstdc++.a` and `libsupc++.a`.

In both `libc.a` and `libg.a`, five of 627 members had different hashes.
The affected Newlib objects were `libc_a-dtoa.o`, `libc_a-gdtoa-dmisc.o`,
`libc_a-gdtoa-gethex.o`, `libc_a-mprec.o` and `libc_a-strtodg.o`.
All five contained different build paths. Newlib's `eBalloc` wrapper
checks the result of `Balloc` and passes `__FILE__` to the assertion
handler. The path survives debug stripping as ordinary program data.
The extracted `.text` sections of the five `libc.a` objects were
byte-identical between the native and Docker builds.

Investigate future differences even in these same members. Compare the
objects byte by byte with `cmp -l` and identify the affected sections.
Path matches are clues. Abbreviated hashes alone cannot establish
complete binary equivalence.
