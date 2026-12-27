#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare a core instruction trace with a MAME debugger trace.

Usage: cmptrace.py <core.trace> <mame.tr> [--skip-core N] [--skip-mame N] [--ctx N]
                   [--z80rom main.bin]

core.trace: "frame PC [IR]" per instruction (POLE_TRACE in jtpole_sub /
jtpole_main); lines with "NVI" mark an interrupt entry and are ignored.
mame.tr: MAME "trace <file>,<cpu>,noloop" output, "PC: disassembly".
Prints the number of matching instructions and the first divergence with
context from both sides. The Z80 trace of the core logs every M1 cycle, so
with --z80rom the M1 cycles that follow a CB/DD/ED/FD prefix are dropped
(the opcodes are taken from the ROM image).
"""
import sys, argparse

def core_pcs(path):
    for line in open(path):
        f = line.split()
        if len(f) < 2 or f[1] == 'NVI':
            continue
        yield int(f[0]), int(f[1], 16)

def mame_pcs(path):
    for line in open(path, errors='replace'):
        if len(line) < 5 or line[4] != ':':
            continue
        try:
            yield int(line[:4], 16), line.rstrip()
        except ValueError:
            continue

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('core'); ap.add_argument('mame')
    ap.add_argument('--skip-core', type=int, default=0)
    ap.add_argument('--skip-mame', type=int, default=0)
    ap.add_argument('--ctx', type=int, default=8)
    ap.add_argument('--z80rom')
    ap.add_argument('--resync', type=int, default=0,
        help='skip up to N entries on either side to realign (trace glitches, NMI dummy fetches)')
    a = ap.parse_args()
    c = list(core_pcs(a.core))[a.skip_core:]
    if a.z80rom:
        rom = open(a.z80rom, 'rb').read()
        out, prev = [], None
        for e in c:
            if prev is not None and prev < len(rom) and rom[prev] in (0xCB, 0xDD, 0xED, 0xFD) \
               and e[1] == prev + 1:
                prev = None
                continue
            out.append(e)
            prev = e[1]
        c = out
    m = list(mame_pcs(a.mame))[a.skip_mame:]
    i = j = 0
    skips = []
    W = 4   # entries that must agree after a realignment
    def agree(ci, mj):
        return all(ci+k < len(c) and mj+k < len(m) and c[ci+k][1] == m[mj+k][0] for k in range(W))
    while i < len(c) and j < len(m):
        if c[i][1] == m[j][0]:
            i += 1; j += 1
            continue
        fixed = False
        for d in range(1, a.resync + 1):
            if agree(i+d, j):
                skips.append((i, j, f'core +{d}')); i += d; fixed = True; break
            if agree(i, j+d):
                skips.append((i, j, f'mame +{d}')); j += d; fixed = True; break
        if not fixed:
            break
    print(f"core {len(c)} instructions, MAME {len(m)}; {j} MAME instructions matched", end='')
    print(f" with {len(skips)} realignments" if a.resync else " from the start")
    for s_ in skips[:20]:
        print(f"   realigned at core {s_[0]} (frame {c[s_[0]][0]}) / MAME {s_[1]}: {s_[2]}")
    if i < len(c) and j < len(m):
        print(f"first divergence at core {i} (frame {c[i][0]}) / MAME {j}")
        for k in range(-a.ctx, a.ctx):
            if 0 <= i+k < len(c) and 0 <= j+k < len(m):
                mark = '>>' if k == 0 else '  '
                print(f"{mark} core {c[i+k][1]:04X} | mame {m[j+k][1]}")
    return 0

if __name__ == '__main__':
    sys.exit(main())
