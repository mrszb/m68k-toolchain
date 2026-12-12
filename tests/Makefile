#
# Bare-metal m68k-elf toolchain regression suite.
#
# Checks CPU32 instruction compatibility, selected Newlib and libgcc
# functionality, and C++23 standard library modules (std and std.compat).
#
# Static instruction checks complement execution in the Musashi 68020
# emulator, which does not enforce CPU32 instruction restrictions.
#
#   make            same as make check
#   make check      cpu32 + run + cxx23
#   make cpu32      static check: libc.a, libm.a, libgcc.a and the test
#                   program contain only instructions the CPU32 can execute
#   make run        build newlib_test and run it bare metal in m68krun
#                   (Musashi 680x0 core); exit status = number of failures
#   make modules       build C++23 compiled module interfaces
#   make cxx23-build   compile and link both C++23 test programs
#   make cxx23-cpu32   check CPU32 instructions in both executables
#   make cxx23-run     execute both C++23 test programs
#   make cxx23         complete C++23 regression
#   make clean         remove generated build files
#   make distclean     also remove the Musashi checkout
#
# Needs: m68k-elf-gcc and m68k-elf-g++ on PATH (or CROSS_COMPILE=...), a host C compiler,
# python3, git (first run clones Musashi into ./musashi).
#

CROSS_COMPILE ?= m68k-elf-
CC      = $(CROSS_COMPILE)gcc
CXX     = $(CROSS_COMPILE)g++
NM      = $(CROSS_COMPILE)nm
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

check: cpu32 run cxx23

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


# --------------------------------------------------------------- C++23 modules
CXXBUILD = $(BUILD)/cxx23
CXXFLAGS = $(CFLAGS) -std=gnu++23 -fmodules

# Locate the installed standard library module sources.
MODULE_DIR = $(dir $(shell $(CXX) $(CPUFLAGS) -print-file-name=libstdc++.a))../include/c++/$(shell $(CXX) -dumpversion)/bits

CXX_TESTS = std_test std_compat_test
CXX_ELFS = $(addprefix $(CXXBUILD)/,$(addsuffix .elf,$(CXX_TESTS)))
CXX_BINS = $(CXX_ELFS:.elf=.bin)

$(CXXBUILD)/gcm.cache/std.gcm: $(MODULE_DIR)/std.cc
	@mkdir -p $(CXXBUILD)
	cd $(CXXBUILD) && $(CXX) $(CXXFLAGS) \
	    -fmodule-only -c $(abspath $<)

$(CXXBUILD)/gcm.cache/std.compat.gcm: $(MODULE_DIR)/std.compat.cc $(CXXBUILD)/gcm.cache/std.gcm
	cd $(CXXBUILD) && $(CXX) $(CXXFLAGS) \
	    -fmodule-only -c $(abspath $<)

modules: $(CXXBUILD)/gcm.cache/std.gcm $(CXXBUILD)/gcm.cache/std.compat.gcm

$(CXXBUILD)/std_test.o: std_test.cpp $(CXXBUILD)/gcm.cache/std.gcm
	cd $(CXXBUILD) && $(CXX) $(CXXFLAGS) \
	    -c $(abspath $<) -o $(notdir $@)

$(CXXBUILD)/std_compat_test.o: std_compat_test.cpp $(CXXBUILD)/gcm.cache/std.compat.gcm
	cd $(CXXBUILD) && $(CXX) $(CXXFLAGS) \
	    -c $(abspath $<) -o $(notdir $@)

$(CXXBUILD)/%.elf: $(CXXBUILD)/%.o $(BUILD)/crt0.o $(BUILD)/syscalls.o test.ld
	$(CXX) $(CPUFLAGS) -nostdlib -T test.ld \
	    -Wl,--gc-sections -Wl,--no-warn-rwx-segments \
	    -Wl,-Map=$(@:.elf=.map) \
	    $(BUILD)/crt0.o $< $(BUILD)/syscalls.o \
	    -Wl,--start-group -lstdc++ -lm -lc -lgcc -Wl,--end-group \
	    -o $@
	$(SIZE) $@

$(CXXBUILD)/%.bin: $(CXXBUILD)/%.elf
	$(OBJCOPY) -O binary $< $@

cxx23-build: $(CXX_ELFS)

cxx23-cpu32: cxx23-build
	@echo "== C++23 CPU32 instruction check"
	$(PYTHON) cpu32_check.py --objdump $(OBJDUMP) $(CXX_ELFS)

cxx23-run: $(CXX_BINS) $(BUILD)/m68krun
	@set -e; for bin in $(CXX_BINS); do \
	    echo "== running $$bin in m68krun"; \
	    $(BUILD)/m68krun $$bin; \
	done

cxx23: cxx23-build cxx23-cpu32 cxx23-run

.PHONY: modules cxx23-build cxx23-cpu32 cxx23-run cxx23
