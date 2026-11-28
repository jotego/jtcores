#!/usr/bin/env python3
# DAB check against the Zilog refman table (PDF 94), not MAME: every BCD
# addition and subtraction of two bytes 00-99 (20000 cases) through ADDB/SUBB
# flags, then DAB in jtz8000_alu (dab_tb.v). The manual's addition table omits
# the row C=1, H=1 (e.g. 99+99): its ninth row here (hi 0-3, lo 0-3, add 66h,
# C=1) is INFERRED. Run from this folder after
# jtframe ucode jtz8000 z8002 (sim.sh does it).
import subprocess, sys, os

def bcd(n): return (n // 10) << 4 | n % 10

def table(c, a, h, d):
    """refman PDF 94: returns (number added, carry after)"""
    hi, lo = a >> 4, a & 15
    rows_add = [(0,0,9,0,0,9,0x00,0), (0,0,8,0,10,15,0x06,0), (0,0,9,1,0,3,0x06,0),
                (0,10,15,0,0,9,0x60,1), (0,9,15,0,10,15,0x66,1), (0,10,15,1,0,3,0x66,1),
                (1,0,2,0,0,9,0x60,1), (1,0,2,0,10,15,0x66,1), (1,0,3,1,0,3,0x66,1)]
    rows_sub = [(0,0,9,0,0,9,0x00,0), (0,0,8,1,6,15,0xFA,0), (1,7,15,0,0,9,0xA0,1),
                (1,6,15,1,6,15,0x9A,1)]
    for (rc, h0, h1, rh, l0, l1, add, cout) in (rows_sub if d else rows_add):
        if c == rc and h0 <= hi <= h1 and h == rh and l0 <= lo <= l1:
            return add, cout
    raise ValueError(f"no table row for C={c} a={a:02X} H={h} D={d}")

vecs, want = [], []
for d in (0, 1):
    for x in range(100):
        for y in range(100):
            A, B = bcd(x), bcd(y)
            if d == 0:
                s = A + B; c = s > 255; h = (A & 15) + (B & 15) > 15
                truth = (bcd((x + y) % 100), int(x + y > 99))
            else:
                s = A - B; c = A < B; h = (A & 15) < (B & 15)
                truth = (bcd((x - y) % 100), int(x < y))
            s &= 255
            add, cout = table(int(c), s, int(h), d)
            exp = ((s + add) & 255, cout)
            assert exp == truth, (d, x, y, exp, truth)
            fin = int(c) << 5 | d << 1 | int(h)   # {C,Z,S,V,D,H}
            vecs.append(f"{fin << 8 | s:04X}")
            want.append(exp)
open("dab.hex", "w").write("\n".join(vecs) + "\n")
import re
pos = re.search(r"alu_sel\s*=\s*ucode_data\[\s*(\d+)\+:", open("z8002_fields.vh").read()).group(1)
hdl = "../../hdl"
subprocess.run(["iverilog", "-g2005", "-DSIMULATION", f"-DALU_POS={pos}", "-o", "dab.vvp", "-I.", "dab_tb.v",
                f"{hdl}/jtz8000_alu.v"], check=True)
out = subprocess.run(["vvp", "-n", "dab.vvp"], capture_output=True, text=True, check=True).stdout.split("\n")
got = [(int(l.split()[0], 16), int(l.split()[1])) for l in out if l and l[0] in "0123456789abcdefABCDEF" and len(l.split()) == 2]
bad = [(i, g, w) for i, (g, w) in enumerate(zip(got, want)) if g != w]
print(f"DAB: {len(got)} cases, {len(bad)} mismatches")
for i, g, w in bad[:10]: print(f"  case {i}: got {g[0]:02X} C={g[1]}, expected {w[0]:02X} C={w[1]}")
sys.exit(1 if bad or len(got) != len(want) else 0)
