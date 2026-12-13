# CPU32 target ABI

Measured properties of the `m68k-elf` CPU32 configuration. For a summary,
see [Target](../README.md#target) in the README.

## Target properties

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

The target name identifies the architecture and ELF target
environment. It does not encode every property of the ABI.

## Fundamental data types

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

## Calling conventions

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

## ABI-sensitive options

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

Because multilib is disabled, the compiler does not provide
automatically selected alternative runtime libraries for these
ABI variants.

GCC can generate code for other m68k processors using `-mcpu=`,
but this does not guarantee compatibility with the supplied
CPU32 runtime libraries.

## Structure layout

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
