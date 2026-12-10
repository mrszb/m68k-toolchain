/* test.ld - newlib_test memory layout for m68krun: 1 MB RAM at 0 */
ENTRY(_start)

MEMORY
{
    RAM (rwx) : ORIGIN = 0x000000, LENGTH = 1M
}

/* bytes kept free below the stack top when the heap grows (syscalls.c) */
__stack_size = 0x8000;
__stack_top  = ORIGIN(RAM) + LENGTH(RAM);

SECTIONS
{
    .vectors : { KEEP(*(.vectors)) } > RAM

    .text :
    {
        *(.text .text.*)
        KEEP(*(.init))
        KEEP(*(.fini))
    } > RAM

    .rodata : { *(.rodata .rodata.*) } > RAM

    .preinit_array :
    {
        PROVIDE_HIDDEN(__preinit_array_start = .);
        KEEP(*(.preinit_array))
        PROVIDE_HIDDEN(__preinit_array_end = .);
    } > RAM
    .init_array :
    {
        PROVIDE_HIDDEN(__init_array_start = .);
        KEEP(*(SORT(.init_array.*)))
        KEEP(*(.init_array))
        PROVIDE_HIDDEN(__init_array_end = .);
    } > RAM
    .fini_array :
    {
        PROVIDE_HIDDEN(__fini_array_start = .);
        KEEP(*(SORT(.fini_array.*)))
        KEEP(*(.fini_array))
        PROVIDE_HIDDEN(__fini_array_end = .);
    } > RAM

    .data : { *(.data .data.*) } > RAM

    .bss (NOLOAD) :
    {
        . = ALIGN(4);
        __bss_start = .;
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > RAM

    . = ALIGN(8);
    end = .;                         /* heap starts here (_sbrk) */
    _end = .;

    /DISCARD/ : { *(.eh_frame*) *(.comment) *(.note*) }   /* .note: e.g. a build ID would land at 0 */
}
