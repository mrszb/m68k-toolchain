#!/usr/bin/env python3
"""
cpu32_check.py - prove that objects, archives or ELF files contain only
instructions the CPU32 core (MC68330/331/332/340...) can execute.

Each file is disassembled twice with objdump:
    -m m68k:cpu32   words the CPU32 cannot decode come out as ".short 0x...."
    -m m68k:68020   the same words decoded for a full 68020

A violation is an address where the CPU32 disassembly shows ".short" but the
68020 disassembly shows a real instruction: something that runs on a 68020
but traps on the CPU32 (bit-field ops, CAS/CAS2, CALLM/RTM, PACK/UNPK, FPU
opcodes, memory-indirect addressing, ...). GCC's inline switch tables
(16-bit offsets right after a PC-indexed jmp) are data and are skipped.

usage: cpu32_check.py [--objdump m68k-elf-objdump] [-v] FILE...
exit status: 0 = clean, 1 = violations found, 2 = tool error
"""
import argparse
import re
import subprocess
import sys

LINE = re.compile(r"^\s*([0-9a-f]+):\s+((?:[0-9a-f]{4} )+)\s*(.*)$")
PCIDX = re.compile(r"jmp\s+%pc@\((?:0x)?([0-9a-f]+)(?: <[^>]*>)?,%[ad]\d")
MEMBER = re.compile(r"^(\S.*):\s+file format ")
SECTION = re.compile(r"^Disassembly of section (\S+):")


def disasm(objdump, path, arch):
    """({(member, section, address): instruction text},
        {(member, section): {address: 16-bit word}})"""
    out = subprocess.run([objdump, "-d", "-m", arch, path],
                         check=True, capture_output=True, text=True).stdout
    member, section, result, words = path, "?", {}, {}
    for line in out.splitlines():
        m = MEMBER.match(line)
        if m:
            member = m.group(1)
            continue
        m = SECTION.match(line)
        if m:
            section = m.group(1)
            continue
        m = LINE.match(line)
        if m:
            addr = int(m.group(1), 16)
            result[(member, section, addr)] = m.group(3).strip()
            sec = words.setdefault((member, section), {})
            for i, w in enumerate(m.group(2).split()):
                sec[addr + 2 * i] = int(w, 16)
    return result, words


def jump_tables(insns, words):
    """Addresses inside inline switch tables, which are data, not code.

    m68k GCC emits  jmp %pc@(T,%dN:w)  with a table T of signed 16-bit
    offsets (relative to T) right after it. The table ends at the first word
    that is not a plausible case label: odd, pointing outside the section,
    or at/after the lowest forward label seen so far (code follows the
    table). Labels before the jmp are allowed and do not end the table."""
    data = set()
    for (member, section, addr), text in insns.items():
        m = PCIDX.search(text)
        if not m:
            continue
        sec = words.get((member, section), {})
        if not sec:
            continue
        lo, hi = min(sec), max(sec) + 2
        base = int(m.group(1), 16)
        if not addr < base <= addr + 16:
            continue
        pos, first_label = base, hi
        while pos < first_label and pos in sec:
            off = sec[pos] - 0x10000 if sec[pos] & 0x8000 else sec[pos]
            target = base + off
            if off & 1 or not lo <= target < hi:
                break
            if target >= base:               # backward labels do not bound it
                first_label = min(first_label, target)
            data.add((member, section, pos))
            pos += 2
    return data


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--objdump", default="m68k-elf-objdump")
    ap.add_argument("-v", "--verbose", action="store_true")
    ap.add_argument("files", nargs="+")
    args = ap.parse_args()

    total_bad = 0
    for path in args.files:
        try:
            cpu32, words = disasm(args.objdump, path, "m68k:cpu32")
            m020, _ = disasm(args.objdump, path, "m68k:68020")
        except (OSError, subprocess.CalledProcessError) as e:
            print(f"cpu32_check: {path}: {e}", file=sys.stderr)
            return 2

        tables = jump_tables(cpu32, words)
        bad = sorted(k for k, text in cpu32.items()
                     if text.startswith(".short") and k not in tables
                     and k in m020 and not m020[k].startswith(".short"))
        total_bad += len(bad)
        status = "OK" if not bad else f"{len(bad)} CPU32-illegal instruction(s)"
        print(f"cpu32_check: {path}: {len(cpu32)} instructions, {status}")
        for member, section, addr in bad[: None if args.verbose else 10]:
            where = member if member == path else f"{path}({member.split('(')[-1].rstrip(')')})"
            print(f"    {where} {section}+{addr:#x}: {m020[(member, section, addr)]}")
        if len(bad) > 10 and not args.verbose:
            print(f"    ... {len(bad) - 10} more (use -v)")

    return 1 if total_bad else 0


if __name__ == "__main__":
    sys.exit(main())
