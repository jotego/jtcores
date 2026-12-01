#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
# SPDX-License-Identifier: GPL-3.0-or-later
# Engine generator: two SN7497 (board, sheet 9B) against MAME's uniform rate.
# Builds the engine DAC stream at 192 kHz for one XSON/XSOUND setting both
# ways and writes 1/6 octave spectra (before = MAME, after = board, with the
# ROM halves of sheet 9B).
# usage: eng7497.py polepos.rom xson xsound out.csv
import sys
import numpy as np

rom = open(sys.argv[1], "rb").read()[8 + 0x14000:8 + 0x18000]
msb, lsb = int(sys.argv[2]), int(sys.argv[3]) & 62
out = sys.argv[4]
FS = 192000
N = FS // 2   # half a second


def gates(c, rate):
    sel = [0] * 6
    sel[5] = c & 1 == 0
    for j in range(1, 6):
        sel[5 - j] = (c & ((1 << j) - 1)) == (1 << j) - 1 and not (c >> j) & 1
    return any(sel[i] and rate >> i & 1 for i in range(6))


# board: 11C counts every 16H, 12B when 11C is at 63
hi = lo = 0
cnt = 0
board = np.zeros(N)
base = (msb >> 3) * 0x800          # MAME's order
base_b = ((msb >> 3) ^ 4) * 0x800   # board: XSON5 = 0 enables 12E, the second half
for i in range(N):
    zh = gates(hi, msb)
    zl = hi == 63 and gates(lo, lsb)
    if zh or zl:
        cnt = (cnt + 1) & 0x7ff
    board[i] = rom[base_b + cnt]
    if hi == 63:
        lo = (lo + 1) & 63
    hi = (hi + 1) & 63

# MAME: uniform position step at the MAME rate, ROM read every sample
clock = 192000 * ((msb + 1) * 64 + lsb + 1) / 4096
pos = 0.0
mame = np.zeros(N)
for i in range(N):
    mame[i] = rom[base + (int(pos) & 0x7ff)]
    pos += clock / FS


def bands(x):
    x = x - x.mean()
    sp = np.abs(np.fft.rfft(x * np.hanning(len(x)))) ** 2
    f = np.fft.rfftfreq(len(x), 1 / FS)
    edges = 50 * 2 ** (np.arange(0, 60) / 6)
    return [(np.sqrt(a * b), 10 * np.log10(sp[(f >= a) & (f < b)].sum() + 1e-20)) for a, b in zip(edges[:-1], edges[1:])]


bm, bb = bands(mame), bands(board)
mm, mb = max(b[1] for b in bm), max(b[1] for b in bb)
with open(out, "w") as fo:
    fo.write("# engine DAC stream, XSON=%d XSOUND=%d. board N=%d, MAME N=%d (per 4096 16H). "
             "dB re strongest band, before the filters\n" % (msb, lsb, 64 * msb + lsb, (msb + 1) * 64 + lsb + 1))
    fo.write("hz,mame_db,board_db\n")
    for (f, a), (_, b) in zip(bm, bb):
        fo.write("%.0f,%.1f,%.1f\n" % (f, a - mm, b - mb))
print("N board %d, MAME %d, pitch ratio %.4f" % (64 * msb + lsb, (msb + 1) * 64 + lsb + 1,
      (64 * msb + lsb) / ((msb + 1) * 64 + lsb + 1)))
