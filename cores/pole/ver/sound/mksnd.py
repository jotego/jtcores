#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
# SPDX-License-Identifier: GPL-3.0-or-later
# Sound version of ver/cus/mklog.py, for polesnd.lua logs.
# Merges the two logs of pole06.lua (error.log from the debugger and the Lua
# log) into the stimulus file read by test.v. One event per line:
#   <tick> <type> <a> <b>
# tick: 6.144 MHz periods since power-up (one Z80 cycle is two ticks)
# type: 0 06XX write  a=A8 b=data
#       1 06XX read   a=A8 b=data returned by MAME
#       2 LS259 write a=bit b=value
#       3 ADC write
#       4 ADC read    b=data returned by MAME
#       5 NMI entry (Z80 fetch from 0066)
#       6 input       a=0 IN0 coin 1 (1 = pressed), 1 ACCEL, 2 STEER  b=value
#       7 end of frame a=frame number
#       8 WSG register write a=offset (0-3F, from 83C0) b=data
#       9 A200 write (XSOUND) b=data
#      10 A300 write (XSON) b=data
# The debugger logs the cycle count at the start of the instruction (curpc
# gives its address). The access itself happens later: MEMCYC gives the Z80
# cycles before the memory or I/O cycle of each instruction used by the
# polepos Z80 program, as in MAME's z80 core. The 06XX timer alignment needs
# it: a control write that lands past a 64H edge starts the timer one 64H
# period later.
# With a log from MCU=1, it also writes <out>.52 (52XX DAC values, one per
# OUTP) and <out>.54 (54XX outputs: "0 <CF> <A>" per OUTO, "1 <Y> <A>" per
# OUT), in program order with the MCU machine cycle count as last field.
# usage: mklog.py error.log lua.log polepos.rom out.txt [last frame]
# The outputs come from copyrighted ROMs: keep them out of git (mkref.sh).
import os
import sys


MEMCYC = {  # (first opcode bytes, access): cycles
    ("32", "W"): 10,    # LD (nn),A
    ("3a", "R"): 10,    # LD A,(nn)
    ("36", "W"): 7,     # LD (HL),n
    ("77", "W"): 4,     # LD (HL),A
    ("7e", "R"): 4,     # LD A,(HL)
    ("12", "W"): 4,     # LD (DE),A
    ("1a", "R"): 4,     # LD A,(DE)
    ("eda0", "R"): 8,   # LDI
    ("eda0", "W"): 11,
    ("d3", "AW"): 7,    # OUT (n),A
    ("db", "AR"): 7,    # IN A,(n)
}

errlog, lualog, romfile, out = sys.argv[1:5]
last = int(sys.argv[5]) if len(sys.argv) > 5 else 1 << 30
rom = open(romfile, "rb").read()[8:8 + 0x4000]
unknown = set()


def acc_tick(cyc, kind, pc):
    for n in (2, 1):
        c = MEMCYC.get((rom[pc:pc + n].hex(), kind))
        if c is not None:
            return int(cyc) * 2 + 2 * c - 2
    unknown.add((kind, "%04X" % pc, rom[pc:pc + 3].hex()))
    return int(cyc) * 2 + 18


ev = []
s52, s54 = [], []
for l in open(errlog, encoding="utf-8", errors="ignore"):
    p = l.split()
    if not p:
        continue
    k = p[0]
    if k in ("W", "R"):
        t = acc_tick(p[1], k, int(p[4], 16))
        a = int(p[2], 16)
        d = int(p[3], 16)
        if (a & 0xf000) == 0x9000:
            ev.append((t, 0 if k == "W" else 1, (a >> 8) & 1, d))
        elif k == "W" and (a & 0xfff8) == 0xa000:
            ev.append((t, 2, a & 7, d & 1))
        elif k == "W" and (a & 0xf3c0) == 0x83c0:
            ev.append((t, 8, a & 0x3f, d))
        elif k == "W" and (a & 0xff00) in (0xa200, 0xa300):
            ev.append((t, 9 if (a & 0xff00) == 0xa200 else 10, 0, d))
    elif k == "AW":
        ev.append((acc_tick(p[1], k, int(p[2], 16)), 3, 0, 0))
    elif k == "AR":
        ev.append((acc_tick(p[1], k, int(p[3], 16)), 4, 0, int(p[2], 16)))
    elif k == "P52":
        s52.append("%d %d" % (int(p[2], 16), int(p[1])))
    elif k == "O54":
        s54.append("0 %d %d %d" % (int(p[2], 16), int(p[3], 16), int(p[1])))
    elif k == "U54":
        s54.append("1 %d %d %d" % (int(p[2], 16), int(p[3], 16), int(p[1])))
    elif k == "N":
        ev.append((int(p[1]) * 2, 5, 0, 0))
ports = {"coin": 0, "accel": 1, "steer": 2}
tend = None
for l in open(lualog):
    p = l.split()
    if p[0] == "F":
        t = int(p[1]) * 6144 // 1000000000
        f = int(p[2])
        ev.append((t, 7, f, 0))
        if f == last:
            tend = t
    elif p[0] == "D":
        print("DIP switches: DSWA=%s DSWB=%s" % (p[1], p[2]))
    elif p[0] == "I":
        t = int(p[1]) * 6144 // 1000000000
        ev.append((t, 6, ports[p[2]], int(p[3], 16)))
ev.sort(key=lambda e: (e[0], e[1] == 7))
# F54=<first>,<last> (as for polesnd.lua): 54XX command 0x70 becomes 0x7F
f54 = [int(x) for x in os.environ.get("F54", "0,0").split(",")]
if f54[1] > 0:
    ctrl, fcur, nsub = 0, 0, 0
    for i, e in enumerate(ev):
        if e[1] == 7:
            fcur = e[2]
        elif e[1] == 0 and e[2] == 1:
            ctrl = e[3]
        elif e[1] == 0 and e[2] == 0 and (ctrl & 0x18) == 0x08 and f54[0] <= fcur <= f54[1] and e[3] == 0x70:
            ev[i] = (e[0], 0, 0, 0x7f)
            nsub += 1
    print("F54: %d commands changed" % nsub)
with open(out, "w") as f:
    for e in ev:
        if tend is not None and e[0] > tend:
            break
        f.write("%d %d %d %d\n" % e)
if s52 or s54:
    open(out + ".52", "w").write("\n".join(s52) + "\n")
    open(out + ".54", "w").write("\n".join(s54) + "\n")
for u in sorted(unknown):
    print("mklog: no access timing for %s at %s (%s), 9 cycles used" % u)
