# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

Build recipes, local patches and a regression suite for a bare-metal `m68k-elf` C/C++ cross-toolchain (GCC 16.2.0, binutils 2.47, Newlib 4.6.0.20260123) targeting the Motorola **CPU32** core, built with crosstool-NG. There is no application code: the build inputs are the files that matter. `README.md` is the user guide (install, Docker images, Compiler Explorer, writing bare-metal programs, known limitations, testing). Reference material is in `docs/`: `ABI.md` (types, calling conventions, ABI-sensitive options), `VALIDATION.md` (measured reference results, image sizes, native-vs-Docker comparison) and `DEVELOPMENT.md` (naming internals, crosstool-NG pin, the GCC patch, updating Compiler Explorer, manual build order). Keep that split when adding documentation.

## Notes and history

Investigation notes, validation reports and evidence archives live outside the repo in `~/notes/m68k-toolchain`. **Read the relevant notes before changing the Dockerfile or build scripts.** Start with `docs/INDEX.md` (topic reports: 04 crosstool-NG integration, 05 native build, 06 Docker build, 07 regression tests, 11 future Newlib variants). Per-milestone evidence is in `2026-12-gcc16-cxx23-modules/archives/<date>-<topic>/`. Each has an `INDEX.md`, a `VALIDATION.md` or `VERIFICATION.md`, and a `SHA256SUMS` you can check with `sha256sum --strict -c SHA256SUMS`. The `2026-12-13-docker-image-standardization*` archives hold the current validated baseline: image IDs, cycle counts, firmware hashes and the tag-promotion rollback procedure.

## Session reports

At the end of each task, or when asked to "write the session report", write a short report to `~/notes/m68k-toolchain/sessions/YYYY-MM-DD-<topic>.md` (create `sessions/` if missing). If a report for the same day and topic already exists, append to it instead of overwriting. Include:

- Goal
- What was done
- Branches and commits (hashes), plus whether anything was merged or pushed
- Test and build results: pass/fail with the key numbers (failed checks, emulator cycles, CPU32 violations, build time, image IDs/sizes)
- Anything that failed, and why
- Open questions and next steps

Summarize logs; don't paste them. Point to the log file path instead.

## Commands

Native build (installs deps via apt-get/dnf with sudo, builds crosstool-NG into `.crosstool/`, builds the toolchain in `.crosschainbuild/`; ~16 min measured at -j25 with a warm `~/src` tarball cache). The script deletes and recreates `.crosschainbuild/`, so back up an existing install of the same GCC version before rerunning it:

```sh
./m68k_cross_on_debian.sh
export PATH="$HOME/x-tools/m68k-elf/bin:$PATH"   # stable symlink to m68k-elf-gcc-<ver>-x64-linux
```

Docker build (linux/amd64, BuildKit). Each build takes **10–15 min** (a clean `--no-cache` test build measured 13m39s). Run it in the background, write output to a log and tail it, rather than blocking on it. `test` runs the full regression suite during the build:

```sh
docker build --progress=plain --target test -t m68k-toolchain:test-candidate . > docker-test.log 2>&1   # run in background
tail -f docker-test.log
docker run --rm m68k-toolchain:test sh -ec 'make clean && make check'
```

Images are local only and have never been pushed to a registry. The standard tags `m68k-toolchain:{runtime,emulator,test}` and their `16.2.0-cpu32-*` aliases point at the validated images. `m68kcross:latest` and `m68k-toolchain:test-legacy-20261212` are older aliases. Building straight to a standard tag moves it, so use a `-candidate` tag and promote it only after validation, as the previous Docker work did. The README's `docker build --target … -t m68k-toolchain:<role>` commands are for fresh setups. `m68k-toolchain:explorer` (Compiler Explorer on top of `emulator`) is browser-tested: assembly, object and execution views, including the cycle-limit path (an endless loop returns exit 124 after 200 M cycles). It has no `16.2.0-cpu32-*` alias and no regression-suite validation of its own.

On a first run of a new or changed image, don't use `--rm`: if the container exits, `--rm` deletes its logs along with it. Run detached with `--name`, read `docker logs`, and `docker rm -f` it afterwards. Always pass `curl -m <seconds>` when probing a container. Docker Desktop's port proxy accepts connections even when nothing is listening, so a curl without a timeout hangs instead of failing.

Regression suite (needs the cross toolchain on PATH, host cc, python3, git; first run clones Musashi into `tests/musashi`):

```sh
export PATH=~/x-tools/m68k-elf/bin:$PATH   # native host only; all three Docker images already set PATH
make -C tests clean check          # everything from scratch: cpu32 + run + cxx23
make -C tests cpu32                # static CPU32 instruction check of libc/libm/libgcc + newlib_test.elf
make -C tests run                  # newlib_test in the emulator; exit status = number of failed checks
make -C tests cxx23                # C++23 `import std` / `import std.compat` build, check and run
make -C tests CROSS_COMPILE="$HOME/x-tools/m68k-elf/bin/m68k-elf-" check   # alternate compiler
python3 tests/cpu32_check.py --objdump m68k-elf-objdump -v some.elf       # check one file
```

Run `make -C tests clean` after changing the toolchain or compiler flags: generated `.gcm` module interfaces and objects are compiler-specific.

Compare two toolchain builds (e.g. native vs Docker): `tools/libhash.sh <toolchain-root>` and `tools/libmembers.sh <absolute-archive-path>`. The validated baseline matched 13 of 15 archives. Five Newlib members of `libc.a`/`libg.a` differed only because `__FILE__` build paths survive debug stripping, and their `.text` was byte-identical. Don't wave off future differences, even in those same members: compare them with `cmp -l` and extract the sections (see `docs/VALIDATION.md`).

## Architecture

**One configuration, two build paths.** `ct-ng-m68k-config.txt` and `patches/` are shared by `m68k_cross_on_debian.sh` and the `Dockerfile`. Keep these in sync when changing either:
- The crosstool-NG revision `CT_NG_VERSION` (pinned commit `f2fa51d…`) is hard-coded in both the script and a Dockerfile `ARG`. Overriding it is possible, but the result needs its own validation.
- The Dockerfile applies a `sed` on top of the shared config: it sets `CT_PREFIX_DIR=/home/x-tools/m68k-elf` and disables the progress bar. Both paths then run `ct-ng upgradeconfig`, so the effective versions can differ from the saved file. MPFR is the known example.
- `CT_OMIT_TARGET_VENDOR=y` is what produces `m68k-elf` instead of `m68k-unknown-elf`. `CT_TARGET_VENDOR=""` alone is not enough.

**Local patches** live at `patches/<component>/<version>/NNNN-description.patch` and are found via `CT_LOCAL_PATCH_DIR="${CT_TOP_DIR}/patches"`. They are version-specific, so a GCC upgrade needs a new directory and a re-review. The one current patch guards C99 math exports in `libstdc++-v3/src/c++23/std-clib.cc.in`. Without it, the `std` module fails to compile because Newlib's CPU32 configuration lacks the `long double` math functions and libstdc++ therefore leaves `_GLIBCXX_USE_C99_MATH_FUNCS` undefined. **Never rewrite whitespace inside `patches/*.patch`.** Leading spaces on context lines and trailing blanks are significant to `patch`. `.gitattributes` forces LF and disables `blank-at-eol` checking for patches, and an editor or formatter "cleanup" will break them.

**Dockerfile stages:** `crosstool-ng` → `build` (runs `ct-ng build` as user `builder` with UID 1000, because ct-ng refuses root) → `support` (builds tests and the emulator) → `test` (default CMD `make check`). In parallel, `toolchain` (a fresh slim Debian that COPYs only the installed prefix) → `runtime` (the default target) and `emulator`. `emulator` adds `m68krun`, `cpu32_check.py` and a BSP at `$M68K_BSP=/opt/m68k/emulator` (`crt0.o`, `syscalls.o`, `test.ld`, `Makefile`). `.dockerignore` excludes everything by default and then whitelists the config, `patches/`, `tests/` (minus `tests/build` and `tests/musashi`) and `tools/*.sh`. Update it when a new file must be copied into the image.

**Test harness: two complementary checks.**
- `tests/m68krun.c` wraps the Musashi emulator (pinned `313ebf1`) in **68020** mode, because Musashi has no CPU32 model. Its memory map must match `test.ld` and `syscalls.c`: 1 MiB RAM at 0, and MMIO at `0xF00000` for console, exit, fault vector and fault PC. Exit codes: the program's status, 124 for the cycle limit, 125 for a CPU exception, 126 for a load failure.
- Because the emulator would happily execute 68020-only opcodes, `tests/cpu32_check.py` statically disassembles every artifact twice (`-m m68k:cpu32` and `-m m68k:68020`). Any word that decodes only as 68020 is a violation. Inline switch tables after PC-indexed `jmp` are skipped as data.
- `tests/syscalls.c` defines both the plain (`write`, `sbrk`, …) and underscored syscall names, because Newlib's m68k reentrant wrappers call the plain names (`MISSING_SYSCALL_NAMES`).

## Constraints to keep in mind

- Always compile and link with `-mcpu=cpu32`. Multilib is disabled, so there is exactly one set of runtime libraries. Options like `-malign-int`, `-mshort`, `-mrtd`, `-mhard-float` and `-m68881` break ABI compatibility with those libraries.
- Newlib is built without `%f`, `%lld` and C99 printf/scanf formats (`CT_LIBC_NEWLIB_IO_FLOAT`, `_IO_LL`, `_IO_C99FMT` unset). `-Wformat` will not warn about this.
- Module interfaces: build `std.gcm` before `std.compat.gcm`. The tests use `-std=gnu++23 -fmodules`.
- The installed toolchain is read-only (`CT_PREFIX_DIR_RO=y`). Run `chmod -R u+w` before deleting an old install.
- `docs/manual-build-order.sh` is reference only and is not run by either build. The legacy GCC 11 Vagrant/`virt/` builds are in tag `legacy-gcc11-vagrant`.
