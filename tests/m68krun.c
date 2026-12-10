/*
 * m68krun - run a bare-metal m68k test program on the Musashi 680x0 core
 *
 * Musashi has no CPU32 model, so this runs in 68020 mode. CPU32 is a subset
 * of the 68020 apart from a few CPU32-only opcodes (TBLx, LPSTOP, BGND) that
 * the compiler does not emit; that programs use only CPU32 instructions is
 * proven separately and statically by cpu32_check.py.
 *
 * Memory map (matches test.ld and syscalls.c):
 *   0x000000-0x0FFFFF  1 MB RAM; the binary is loaded at 0, vector 0/1 = SSP/PC
 *   0xF00000           CONSOLE    write byte  -> host stdout
 *   0xF00004           EXIT       write long  -> stop, exit status = value
 *   0xF00008           FAULT_VEC  write long  -> exception vector number
 *   0xF0000C           FAULT_PC   write long  -> stop with "exception" report
 *
 * usage:  m68krun [--max-cycles N] program.bin
 * exit:   the program's exit status (its failure count for newlib_test),
 *         124 = cycle limit reached, 125 = CPU exception, 126 = cannot load
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include "m68k.h"

#define RAM_SIZE   0x100000u
#define IO_BASE    0xF00000u
#define IO_CONSOLE (IO_BASE + 0x0)
#define IO_EXIT    (IO_BASE + 0x4)
#define IO_FVEC    (IO_BASE + 0x8)
#define IO_FPC     (IO_BASE + 0xC)

static uint8_t ram[RAM_SIZE];
static int stopped, exit_status;
static unsigned fault_vec;

static const char *vector_name(unsigned v)
{
    switch (v) {
    case 2:  return "bus error";
    case 3:  return "address error";
    case 4:  return "illegal instruction";
    case 5:  return "divide by zero";
    case 8:  return "privilege violation";
    case 10: return "line 1010 emulator";
    case 11: return "line 1111 emulator (FPU opcode?)";
    case 14: return "format error";
    default: return v >= 32 && v < 48 ? "TRAP #n" : "exception";
    }
}

static void bad_access(const char *what, unsigned addr)
{
    if (stopped)
        return;
    fprintf(stderr, "\n[m68krun] %s at 0x%08x, PC=0x%08x\n",
            what, addr, m68k_get_reg(NULL, M68K_REG_PPC));
    stopped = 1;
    exit_status = 125;
    m68k_end_timeslice();
}

static void io_write(unsigned addr, unsigned value)
{
    switch (addr) {
    case IO_CONSOLE:
        putchar(value & 0xFF);
        break;
    case IO_EXIT:
        fflush(stdout);
        stopped = 1;
        exit_status = (int)(value & 0xFF);
        m68k_end_timeslice();
        break;
    case IO_FVEC:
        fault_vec = value;
        break;
    case IO_FPC:
        fflush(stdout);
        fprintf(stderr, "\n[m68krun] CPU exception: vector %u (%s) at PC=0x%08x\n",
                fault_vec, vector_name(fault_vec), value);
        stopped = 1;
        exit_status = 125;
        m68k_end_timeslice();
        break;
    default:
        bad_access("write to unknown I/O register", addr);
    }
}

/* ---- Musashi memory callbacks ------------------------------------------ */
unsigned int m68k_read_memory_8(unsigned int a)
{
    a &= 0xFFFFFF;
    if (a < RAM_SIZE) return ram[a];
    bad_access("read from unmapped address", a);
    return 0;
}
unsigned int m68k_read_memory_16(unsigned int a)
{
    return (m68k_read_memory_8(a) << 8) | m68k_read_memory_8(a + 1);
}
unsigned int m68k_read_memory_32(unsigned int a)
{
    return (m68k_read_memory_16(a) << 16) | m68k_read_memory_16(a + 2);
}
void m68k_write_memory_8(unsigned int a, unsigned int v)
{
    a &= 0xFFFFFF;
    if (a < RAM_SIZE) ram[a] = (uint8_t)v;
    else if (a >= IO_BASE) io_write(a, v);
    else bad_access("write to unmapped address", a);
}
void m68k_write_memory_16(unsigned int a, unsigned int v)
{
    a &= 0xFFFFFF;
    if (a >= IO_BASE) { io_write(a, v); return; }
    m68k_write_memory_8(a, v >> 8);
    m68k_write_memory_8(a + 1, v);
}
void m68k_write_memory_32(unsigned int a, unsigned int v)
{
    a &= 0xFFFFFF;
    if (a >= IO_BASE) { io_write(a, v); return; }
    m68k_write_memory_16(a, v >> 16);
    m68k_write_memory_16(a + 2, v);
}
/* used by m68kdasm.c, which is not linked, but keep the API complete */
unsigned int m68k_read_disassembler_16(unsigned int a) { return m68k_read_memory_16(a); }
unsigned int m68k_read_disassembler_32(unsigned int a) { return m68k_read_memory_32(a); }

int main(int argc, char **argv)
{
    unsigned long long max_cycles = 4000000000ull;   /* ~4 minutes at 16.7 MHz */
    const char *path = NULL;

    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--max-cycles") && i + 1 < argc)
            max_cycles = strtoull(argv[++i], NULL, 0);
        else
            path = argv[i];
    }
    if (!path) {
        fprintf(stderr, "usage: m68krun [--max-cycles N] program.bin\n");
        return 126;
    }

    FILE *f = fopen(path, "rb");
    if (!f) { perror(path); return 126; }
    size_t n = fread(ram, 1, RAM_SIZE, f);
    int too_big = fgetc(f) != EOF;
    fclose(f);
    if (n < 8 || too_big) {
        fprintf(stderr, "[m68krun] %s: %zu bytes, must be 8..%u\n", path, n, RAM_SIZE);
        return 126;
    }

    m68k_init();
    m68k_set_cpu_type(M68K_CPU_TYPE_68020);
    m68k_pulse_reset();                     /* SSP and PC from 0x0 and 0x4 */

    unsigned long long cycles = 0;
    while (!stopped && cycles < max_cycles)
        cycles += m68k_execute(100000);
    fflush(stdout);

    if (!stopped) {
        fprintf(stderr, "\n[m68krun] cycle limit (%llu) reached, PC=0x%08x\n",
                max_cycles, m68k_get_reg(NULL, M68K_REG_PC));
        return 124;
    }
    fprintf(stderr, "[m68krun] stopped after %llu cycles, exit status %d\n",
            cycles, exit_status);
    return exit_status;
}
