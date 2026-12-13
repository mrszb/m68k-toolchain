/*
 * syscalls.c - the newlib system call layer for m68krun
 *
 * newlib's libc.a does everything (printf, malloc, ...) on top of a handful
 * of OS hooks. On a bare-metal board you provide them; these go to the
 * runner's I/O registers. On an MC68340-based system, for example, the
 * board support package could route console output to the serial module.
 */
#include <errno.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/stat.h>

#define IO_CONSOLE (*(volatile uint8_t *)0xF00000)
#define IO_EXIT    (*(volatile uint32_t *)0xF00004)

extern char end;                /* test.ld: first free byte after .bss */
extern char __stack_top;
extern char __stack_size;       /* its address is the value (test.ld) */

/*
 * Names: newlib's reentrant wrappers (_write_r, _read_r, ...) call either
 * the plain Unix names (write, read, ...) or underscored ones (_write, ...),
 * depending on whether the target defines MISSING_SYSCALL_NAMES. The m68k
 * port does, because libgloss for m68k uses the plain names. Each function
 * is defined under the plain name with an underscored alias, so this file
 * links with either convention. _exit is always underscored.
 */
#define ALIAS(name) __attribute__((alias(#name)))

int write(int fd, const void *buf, size_t len)
{
    (void)fd;                   /* stdout and stderr both go to the console */
    const char *p = buf;
    for (size_t i = 0; i < len; i++)
        IO_CONSOLE = p[i];
    return (int)len;
}

int read(int fd, void *buf, size_t len)
{
    (void)fd; (void)buf; (void)len;
    return 0;                   /* no input: end of file */
}

void _exit(int status)
{
    IO_EXIT = (uint32_t)status;
    for (;;)
        ;
}

/* Grow the heap from 'end' up to the stack's reserved area. malloc calls
   this; returning -1 with ENOMEM makes malloc return NULL. */
void *sbrk(ptrdiff_t incr)
{
    static char *brk = &end;
    char *limit = &__stack_top - (size_t)&__stack_size;
    if (incr > limit - brk || incr < &end - brk) {
        errno = ENOMEM;
        return (void *)-1;
    }
    char *old = brk;
    brk += incr;
    return old;
}

int close(int fd)                        { (void)fd; return -1; }
int fstat(int fd, struct stat *st)       { (void)fd; st->st_mode = S_IFCHR; return 0; }
int isatty(int fd)                       { (void)fd; return 1; }
int lseek(int fd, int off, int whence)   { (void)fd; (void)off; (void)whence; return 0; }
int getpid(void)                         { return 1; }
int kill(int pid, int sig)               { (void)pid; (void)sig; errno = EINVAL; return -1; }

int   _write(int, const void *, size_t)  ALIAS(write);
int   _read(int, void *, size_t)         ALIAS(read);
void *_sbrk(ptrdiff_t)                   ALIAS(sbrk);
int   _close(int)                        ALIAS(close);
int   _fstat(int, struct stat *)         ALIAS(fstat);
int   _isatty(int)                       ALIAS(isatty);
int   _lseek(int, int, int)              ALIAS(lseek);
int   _getpid(void)                      ALIAS(getpid);
int   _kill(int, int)                    ALIAS(kill);

/* __libc_init_array calls _init(); normally from GCC's crti.o, which
   -nostartfiles leaves out */
void _init(void) {}
void _fini(void) {}
