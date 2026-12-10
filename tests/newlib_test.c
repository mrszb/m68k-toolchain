/*
 * newlib_test.c - functional test of the m68k-elf toolchain's run-time
 * libraries: newlib libc and libm, and libgcc (64-bit and soft-float help).
 *
 * Runs bare metal under m68krun. Prints one line per check and returns the
 * number of failed checks as the exit status (0 = all passed).
 *
 * "info" lines are not checks: they show what the newlib configuration
 * chose (float printf, %lld, C99 formats are off in ct-ng-m68k-config.txt).
 */
#include <ctype.h>
#include <errno.h>
#include <math.h>
#include <setjmp.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int checks, failures;

static void check(int ok, const char *what)
{
    checks++;
    if (!ok)
        failures++;
    printf("  %s %s\n", ok ? "ok  " : "FAIL", what);
}

static void check_str(const char *got, const char *want, const char *what)
{
    int ok = strcmp(got, want) == 0;
    check(ok, what);
    if (!ok)
        printf("       got  \"%s\"\n       want \"%s\"\n", got, want);
}

/* compare doubles without printf("%f"), which this newlib does not have */
static void check_near(double got, double want, double tol, const char *what)
{
    int ok = fabs(got - want) <= tol * (fabs(want) > 1.0 ? fabs(want) : 1.0);
    check(ok, what);
    if (!ok)    /* in millionths, since %f is not available */
        printf("       got %ld, want %ld (x 1e-6)\n", (long)(got * 1e6), (long)(want * 1e6));
}

static void section(const char *name) { printf("\n%s\n", name); }

/* ------------------------------------------------------------------ stdio */
static void test_stdio(void)
{
    char buf[128];
    section("stdio");

    snprintf(buf, sizeof buf, "%d|%5d|%-5d|%05d|%+d|%i", -42, 42, 42, 42, 7, -1);
    check_str(buf, "-42|   42|42   |00042|+7|-1", "snprintf integers and widths");

    snprintf(buf, sizeof buf, "%u|%x|%X|%#x|%o|%#o|%lu|%lx",
             4000000000u, 0xbeefu, 0xbeefu, 255u, 8u, 8u, 4294967295ul, 0x12345678ul);
    check_str(buf, "4000000000|beef|BEEF|0xff|10|010|4294967295|12345678",
              "snprintf unsigned, hex, octal, long");

    snprintf(buf, sizeof buf, "[%s][%8s][%-8s][%.3s][%c][%%]", "abc", "right", "left", "truncate", 'Z');
    check_str(buf, "[abc][   right][left    ][tru][Z][%]", "snprintf strings and chars");

    volatile size_t six = 6;                 /* not a constant: no compile-time check */
    int n = snprintf(buf, six, "hello world");
    check(n == 11 && strcmp(buf, "hello") == 0, "snprintf truncation and return value");

    int a = 0, b = 0;
    char word[16] = "";
    int got = sscanf("  42 1f word", "%d %x %15s", &a, &b, word);
    check(got == 3 && a == 42 && b == 0x1f && strcmp(word, "word") == 0, "sscanf %d %x %s");

    check(puts("  (puts writes this line)") >= 0, "puts");
    check(fputs("  (fputs to stderr)\n", stderr) >= 0, "fputs to stderr");
}

/* ----------------------------------------------------------------- string */
static void test_string(void)
{
    char buf[64];
    section("string.h");

    check(strlen("") == 0 && strlen("m68k") == 4, "strlen");
    check(strcmp("abc", "abd") < 0 && strcmp("b", "a") > 0 && strcmp("x", "x") == 0, "strcmp");
    check(strncmp("abcX", "abcY", 3) == 0, "strncmp");

    strcpy(buf, "MC");
    strcat(buf, "68340");
    check_str(buf, "MC68340", "strcpy + strcat");

    const char *s = "a,b,c";
    check(strchr(s, ',') == s + 1 && strchr(s, 'x') == NULL, "strchr");
    s = "path/to/file";
    check(strrchr(s, '/') == s + 7, "strrchr");
    check(strstr("the CPU32 core", "CPU32") != NULL && strstr("abc", "x") == NULL, "strstr");

    for (int i = 0; i < 20; i++)
        buf[i] = (char)('a' + i);
    memmove(buf + 2, buf, 10);                  /* overlapping, forward */
    check(memcmp(buf, "ababcdefghijmnop", 16) == 0, "memmove overlap forward");
    memmove(buf, buf + 2, 10);                  /* overlapping, backward */
    check(memcmp(buf, "abcdefghijijmnop", 16) == 0, "memmove overlap backward");

    memset(buf, 0x5A, 33);
    int all = 1;
    for (int i = 0; i < 33; i++)
        all &= buf[i] == 0x5A;
    check(all, "memset (odd length)");

    /* unaligned copies exercise the word-at-a-time paths */
    char src[40], dst[40];
    for (int i = 0; i < 40; i++)
        src[i] = (char)i;
    memset(dst, 0, sizeof dst);
    memcpy(dst + 1, src + 3, 30);
    check(dst[0] == 0 && dst[1] == 3 && dst[30] == 32 && dst[31] == 0, "memcpy unaligned");

    char tok[] = "a b  c";
    int count = 0;
    for (char *t = strtok(tok, " "); t; t = strtok(NULL, " "))
        count++;
    check(count == 3, "strtok");

    char *d = strdup("heap copy");
    check(d && strcmp(d, "heap copy") == 0, "strdup");
    free(d);
}

/* ----------------------------------------------------------------- stdlib */
static int cmp_int(const void *x, const void *y)
{
    int a = *(const int *)x, b = *(const int *)y;
    return (a > b) - (a < b);
}

static void test_stdlib(void)
{
    section("stdlib.h");

    check(atoi("1234") == 1234 && atoi("-56") == -56, "atoi");
    char *endp;
    check(strtol("-0x7fFF", &endp, 16) == -0x7fff && *endp == 0, "strtol base 16");
    check(strtol("777", NULL, 8) == 511, "strtol base 8");
    errno = 0;
    long big = strtol("99999999999", NULL, 10);
    check(big == 2147483647L && errno == ERANGE, "strtol overflow -> LONG_MAX, ERANGE");
    check(strtoul("4294967295", NULL, 10) == 4294967295ul, "strtoul");

    int v[] = { 9, -3, 7, 0, 42, -100, 5, 5, 1 };
    qsort(v, 9, sizeof v[0], cmp_int);
    int sorted = 1;
    for (int i = 1; i < 9; i++)
        sorted &= v[i - 1] <= v[i];
    check(sorted && v[0] == -100 && v[8] == 42, "qsort");
    int key = 7;
    int *hit = bsearch(&key, v, 9, sizeof v[0], cmp_int);
    check(hit && *hit == 7, "bsearch");

    div_t q = div(-17, 5);
    check(q.quot == -3 && q.rem == -2, "div truncates toward zero");
    check(abs(-5) == 5 && labs(-70000L) == 70000L, "abs, labs");

    srand(1234);
    int r1 = rand(), r2 = rand();
    srand(1234);
    check(rand() == r1 && rand() == r2 && r1 != r2, "rand repeatable after srand");
}

/* ----------------------------------------------------------------- malloc */
static void test_malloc(void)
{
    section("malloc");

    enum { N = 200 };
    unsigned char *p[N];
    int ok = 1;
    for (int i = 0; i < N; i++) {
        size_t sz = 1 + (size_t)(i * 37) % 700;
        p[i] = malloc(sz);
        if (!p[i] || ((uintptr_t)p[i] & 3)) { ok = 0; break; }
        memset(p[i], i & 0xFF, sz);
    }
    check(ok, "200 allocations, 4-byte aligned");

    for (int i = 0; i < N; i += 2) {
        free(p[i]);
        p[i] = NULL;
    }
    for (int i = 1; i < N && ok; i += 2) {
        size_t sz = 1 + (size_t)(i * 37) % 700;
        for (size_t j = 0; j < sz; j++)
            if (p[i][j] != (i & 0xFF)) { ok = 0; break; }
    }
    check(ok, "contents intact after freeing every other block");

    unsigned char *r = malloc(16);
    memcpy(r, "0123456789abcdef", 16);
    r = realloc(r, 5000);
    check(r && memcmp(r, "0123456789abcdef", 16) == 0, "realloc keeps contents");
    free(r);

    int *z = calloc(1000, sizeof *z);
    int zero = z != NULL;
    for (int i = 0; zero && i < 1000; i++)
        zero = z[i] == 0;
    check(zero, "calloc returns zeroed memory");
    free(z);

    for (int i = 1; i < N; i += 2)
        free(p[i]);

    errno = 0;
    void *huge = malloc(4u * 1024 * 1024);      /* more than the 1 MB of RAM */
    check(huge == NULL && errno == ENOMEM, "malloc beyond the heap -> NULL, ENOMEM");

    void *again = malloc(100000);
    check(again != NULL, "heap still usable after a failed malloc");
    free(again);
}

/* ---------------------------------------------------------------- setjmp */
static jmp_buf jb;
static int depth;

static void dive(int n)
{
    depth = n;
    if (n == 5)
        longjmp(jb, 99);
    if (n < 10)
        dive(n + 1);
}

static void test_setjmp(void)
{
    section("setjmp/longjmp, ctype");
    volatile int stage = 0;
    int rc = setjmp(jb);
    if (rc == 0) {
        stage = 1;
        dive(0);
        stage = 2;                               /* never reached */
    }
    check(rc == 99 && stage == 1 && depth == 5, "longjmp out of 5 nested calls");

    check(isdigit('7') && !isdigit('x') && isalpha('Q') && isspace('\t'), "ctype classes");
    check(toupper('m') == 'M' && tolower('K') == 'k' && toupper('1') == '1', "toupper/tolower");
}

/* ---------------------------------------------------- libgcc: 64-bit math */
static void test_libgcc_64(void)
{
    section("libgcc 64-bit integer helpers");

    /* volatile divisors: with a constant one GCC may avoid the library call */
    volatile unsigned long long u = 0xFFFFFFFFFFFFFFFFull, ten = 10;
    check(u / ten == 1844674407370955161ull && u % ten == 5, "unsigned 64-bit / and %");

    volatile long long s = -9000000000000000000ll, seven = 7;
    check(s / seven == -1285714285714285714ll && s % seven == -2, "signed 64-bit / and %");

    volatile unsigned long long m1 = 0x123456789ull, m2 = 0xABCDEFull;
    check(m1 * m2 == 0xC379AAAA375DE7ull, "64-bit multiply");

    volatile unsigned long long sh = 1;
    check((sh << 63) == 0x8000000000000000ull && ((sh << 40) >> 39) == 2, "64-bit shifts");

    volatile unsigned x = 0x00F00000u;
    check(__builtin_clz(x) == 8 && __builtin_ctz(x) == 20 && __builtin_popcount(x) == 4,
          "clz/ctz/popcount");
    volatile unsigned long long y = 1ull << 50;
    check(__builtin_clzll(y) == 13 && __builtin_ctzll(y) == 50, "clzll/ctzll");
}

/* -------------------------------------------- libgcc: soft-float, and libm */
static void test_float(void)
{
    section("soft-float (libgcc) and libm");

    volatile double a = 1.0, b = 3.0;
    check_near(a / b * b, 1.0, 1e-15, "double divide and multiply");
    volatile float fa = 2.5f, fb = 0.1f;
    check_near(fa * fb, 0.25, 1e-6, "float multiply");
    volatile double big = 123456789.75;
    check((long)big == 123456789L && (double)(long)big == 123456789.0, "double <-> long");
    volatile long long ll = 9007199254740993ll;         /* 2^53 + 1 */
    check((long long)(double)ll == 9007199254740992ll, "long long -> double rounds to even");
    volatile double zero = 0.0;
    check(-zero == zero && signbit(-zero) && 1.0 / zero > 1e308 && isnan(zero / zero),
          "signed zero, infinity, NaN");

    const double pi = 3.14159265358979323846;
    check_near(sqrt(2.0), 1.41421356237309504880, 1e-15, "sqrt(2)");
    check_near(sin(pi / 6), 0.5, 1e-15, "sin(pi/6)");
    check_near(cos(pi), -1.0, 1e-15, "cos(pi)");
    check_near(atan2(1.0, 1.0), pi / 4, 1e-15, "atan2(1,1)");
    check_near(exp(1.0), 2.71828182845904523536, 1e-15, "exp(1)");
    check_near(log(1000.0) / log(10.0), 3.0, 1e-15, "log");
    check_near(pow(2.0, 10.0), 1024.0, 0, "pow(2,10)");
    check(floor(-2.5) == -3.0 && ceil(-2.5) == -2.0 && round(2.5) == 3.0, "floor, ceil, round");
    check_near(fmod(7.5, 2.0), 1.5, 0, "fmod");
    check_near(sqrtf(9.0f), 3.0, 0, "sqrtf");
}

/* ---------------------------------------------- configuration, not checks */
static void show_config(void)
{
    char buf[64];
    section("newlib configuration (info only, not checked)");

    snprintf(buf, sizeof buf, "[%f]", 1.5);
    printf("  info printf(\"%%f\", 1.5)       -> %s   (float I/O %s)\n", buf,
           strcmp(buf, "[1.500000]") ? "disabled" : "enabled");

    snprintf(buf, sizeof buf, "[%lld]", 12345678901ll);
    printf("  info printf(\"%%lld\", 12345678901) -> %s   (long long I/O %s)\n", buf,
           strcmp(buf, "[12345678901]") ? "disabled" : "enabled");

    snprintf(buf, sizeof buf, "[%zu]", (size_t)7);
    printf("  info printf(\"%%zu\", 7)          -> %s   (C99 formats %s)\n", buf,
           strcmp(buf, "[7]") ? "disabled" : "enabled");

    /* A conversion the library does not support also leaves its argument
       (or half of it) unread, so every later conversion is shifted. With all
       three formats enabled each line below ends in |9. */
    snprintf(buf, sizeof buf, "[%f|%d]", 1.5, 9);
    printf("  info printf(\"%%f|%%d\", 1.5, 9)        -> %s\n", buf);
    snprintf(buf, sizeof buf, "[%lld|%d]", 12345678901ll, 9);
    printf("  info printf(\"%%lld|%%d\", 12345678901, 9) -> %s\n", buf);
    snprintf(buf, sizeof buf, "[%zu|%d]", (size_t)7, 9);
    printf("  info printf(\"%%zu|%%d\", 7, 9)         -> %s\n", buf);
}

int main(void)
{
    printf("newlib_test: m68k-elf toolchain run-time check\n");

    test_stdio();
    test_string();
    test_stdlib();
    test_malloc();
    test_setjmp();
    test_libgcc_64();
    test_float();
    show_config();

    printf("\nnewlib_test: %d checks, %d failed -> %s\n",
           checks, failures, failures ? "FAIL" : "PASS");
    return failures;
}
