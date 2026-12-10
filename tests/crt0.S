/*
 * crt0.S - minimal startup for newlib_test under m68krun
 *
 * The whole program is loaded into RAM at address 0, so there is no .data
 * to copy; only .bss is cleared. Every exception other than reset goes to
 * _fault, which reports the vector number and PC to the runner and stops.
 */
    .section .vectors, "a"
    .long   __stack_top             /* 0: initial SSP */
    .long   _start                  /* 1: initial PC */
    .rept   254
    .long   _fault                  /* 2..255 */
    .endr

    .text
    .globl  _start
_start:
    lea     __bss_start, %a0
    lea     __bss_end, %a1
1:  cmp.l   %a1, %a0
    bcc.s   2f
    clr.l   (%a0)+
    bra.s   1b
2:
    jsr     __libc_init_array       /* constructors, if any */
    clr.l   -(%sp)                  /* argv = NULL */
    clr.l   -(%sp)                  /* argc = 0 */
    jsr     main
    addq.l  #8, %sp
    move.l  %d0, -(%sp)
    jsr     exit                    /* newlib exit: atexit, flush stdio, _exit */
3:  bra.s   3b

    /* 68020/CPU32 exception frame: SR at 0(sp), PC at 2(sp),
       format/vector-offset word at 6(sp); vector = (offset & 0xFFF) / 4 */
    .globl  _fault
_fault:
    move.w  6(%sp), %d0
    and.l   #0xFFF, %d0
    lsr.l   #2, %d0
    move.l  %d0, 0xF00008           /* FAULT_VEC */
    move.l  2(%sp), 0xF0000C        /* FAULT_PC: runner stops here */
4:  bra.s   4b
