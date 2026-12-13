# Development notes

How the toolchain build is put together, for changing or upgrading it.
For using the toolchain, see the [README](../README.md).

## crosstool-NG pin

Both native and Docker builds use the same crosstool-NG revision:

```
f2fa51d9dbc47b5c1b8191af4eab003265c2812d
```

Both builds also use the same toolchain configuration
(`ct-ng-m68k-config.txt`) and local GCC patches (`patches/`).

- Native and Docker builds pin the same crosstool-NG revision
  by default.
- A different revision can be selected using `CT_NG_VERSION`
  in the native build or the corresponding Docker build argument.
- Local GCC patches are selected according to the GCC version.
  Review them when upgrading GCC.

For the MPFR version that `ct-ng upgradeconfig` selects, see
[MPFR version](VALIDATION.md#mpfr-version).

## Naming internals

The target name `m68k-elf` and the install folder come from these
settings in `ct-ng-m68k-config.txt`:

```
CT_OMIT_TARGET_VENDOR=y
CT_TARGET_VENDOR=""
CT_ARCH_CPU="cpu32"
CT_PREFIX_DIR="${CT_PREFIX:-${HOME}/x-tools}/m68k-elf-gcc-${CT_GCC_VERSION}-x64-linux"
```

`CT_TARGET_VENDOR=""` alone is not enough: crosstool-NG
canonicalises the tuple with `config.sub`, which puts `unknown`
back unless `CT_OMIT_TARGET_VENDOR=y` is set.

## GCC module-export patch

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

Complete C99 mathematical support is a separate
Newlib/libstdc++ improvement and is not provided by
this patch. For what this means for users, see
[C99 math in C++ std::](../README.md#c99-math-in-c-std).

## Updating Compiler Explorer

The `explorer` image pins Compiler Explorer to one commit (`CE_REVISION` in the Dockerfile) and builds it
with the Node.js major version in `NODE_VERSION`. To update, choose a new commit, check that its
`.node-version` is satisfied by `NODE_VERSION`, rebuild the image, and check the three views and
execution again, including the CPU32 warning.

## Manual build order (reference)

The active crosstool-NG configuration builds the main components in this order.

```
binutils -> core GCC -> Newlib -> final GCC
```

`docs/manual-build-order.sh` illustrates this sequence and includes an
optional GDB step. The native and Docker builds do not run that script.
Both disable GDB in the shared configuration (`CT_DEBUG_GDB` is unset).

## Legacy builds

The older Vagrant and `virt/` Docker builds (GCC 11.2)
are kept in the tag `legacy-gcc11-vagrant`.
