#
# Toolchain self-test: does the m68k-elf toolchain produce correct CPU32 code
# with working newlib (libc, libm) and libgcc?
#
#   make            same as make check
#   make check      cpu32 + run
#   make cpu32      static check: libc.a, libm.a, libgcc.a and the test
#                   program contain only instructions the CPU32 can execute
#   make run        build newlib_test and run it bare metal in m68krun
#                   (Musashi 680x0 core); exit status = number of failures
#   make clean
#
# Needs: m68k-elf-gcc on PATH (or CROSS_COMPILE=...), a host C compiler,
# python3, git (first run clones Musashi into ./musashi).
#

CROSS_COMPILE ?= m68k-elf-
CC      = $(CROSS_COMPILE)gcc
OBJCOPY = $(CROSS_COMPILE)objcopy
OBJDUMP = $(CROSS_COMPILE)objdump
SIZE    = $(CROSS_COMPILE)size
HOSTCC ?= cc
PYTHON ?= python3

MUSASHI     ?= musashi
MUSASHI_URL ?= https://github.com/kstenerud/Musashi
MUSASHI_REV ?= 313ebf1

BUILD = build

CPUFLAGS = -mcpu=cpu32
# -fno-builtin: make every strlen, snprintf, sqrt... a real call into newlib,
# not something GCC evaluates at compile time
CFLAGS   = $(CPUFLAGS) -O2 -g -Wall -Wextra -fno-builtin -U_FORTIFY_SOURCE -ffunction-sections -fdata-sections
# --no-warn-rwx-segments: code and data share one RAM region on purpose
LDFLAGS  = $(CPUFLAGS) -nostartfiles -T test.ld -Wl,--gc-sections -Wl,--no-warn-rwx-segments \
           -Wl,-Map=$(BUILD)/newlib_test.map
LDLIBS   = -Wl,--start-group -lc -lm -lgcc -Wl,--end-group

# the libraries the compiler links for -mcpu=cpu32
LIBS_TO_CHECK = $(shell for l in libc.a libm.a libgcc.a; do $(CC) $(CPUFLAGS) -print-file-name=$$l; done)

all: check

check: cpu32 run

# ---------------------------------------------------------------- target side
$(BUILD)/%.o: %.c
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -c -o $@ $<

$(BUILD)/%.o: %.S
	@mkdir -p $(BUILD)
	$(CC) $(CPUFLAGS) -c -o $@ $<

$(BUILD)/newlib_test.elf: $(BUILD)/crt0.o $(BUILD)/syscalls.o $(BUILD)/newlib_test.o test.ld
	$(CC) $(LDFLAGS) -o $@ $(BUILD)/crt0.o $(BUILD)/newlib_test.o $(BUILD)/syscalls.o $(LDLIBS)
	$(SIZE) $@

$(BUILD)/newlib_test.bin: $(BUILD)/newlib_test.elf
	$(OBJCOPY) -O binary $< $@

cpu32: $(BUILD)/newlib_test.elf
	@echo "== CPU32 instruction check"
	@for l in $(LIBS_TO_CHECK); do test -f $$l || { echo "missing $$l"; exit 1; }; done
	$(PYTHON) cpu32_check.py --objdump $(OBJDUMP) $(LIBS_TO_CHECK) $<

run: $(BUILD)/newlib_test.bin $(BUILD)/m68krun
	@echo "== running newlib_test in m68krun"
	$(BUILD)/m68krun $<

# ------------------------------------------------------------------ host side
$(MUSASHI)/m68k.h:
	git clone -q $(MUSASHI_URL) $(MUSASHI)
	git -C $(MUSASHI) checkout -q $(MUSASHI_REV)

$(MUSASHI)/m68kops.c: $(MUSASHI)/m68k.h
	$(HOSTCC) -O2 -o $(MUSASHI)/m68kmake $(MUSASHI)/m68kmake.c
	cd $(MUSASHI) && ./m68kmake

$(BUILD)/m68krun: m68krun.c $(MUSASHI)/m68kops.c
	@mkdir -p $(BUILD)
	$(HOSTCC) -O2 -w -I$(MUSASHI) -I$(MUSASHI)/softfloat -o $@ m68krun.c \
	    $(MUSASHI)/m68kcpu.c $(MUSASHI)/m68kops.c $(MUSASHI)/softfloat/softfloat.c -lm

clean:
	rm -rf $(BUILD)

distclean: clean
	rm -rf $(MUSASHI)

.PHONY: all check cpu32 run clean distclean
