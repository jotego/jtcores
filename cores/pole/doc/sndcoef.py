#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
# SPDX-License-Identifier: GPL-3.0-or-later
# Pole Position sound: analogue constants for jtpole_snd_ana.v, computed from
# the component values of sheets 7B, 9A, 9B and 10A.
# Writes hdl/jtpole_sndcoef.v and hdl/jtpole_sndlut.v.
# Run from cores/pole: python3 doc/sndcoef.py
# ver/sound/compare.py imports it for its reference models.
#
# Filters are discretised with the bilinear transform at fs = 192 kHz (16H),
# direct form I, coefficients Q24 (27 bits). Signals are volts relative to
# VREF (2 V, R116/R117 sheet 9A) in Q21; the WSG nodes use Q20.
# Assumptions (data sheet typical values, not on the sheets):
#   - CD4066B and CD4051B on resistance at VDD = 5 V: 470 ohm
#   - LS273 outputs (wave DAC, sourcing up to 7 mA into R81 220 ohm): high
#     level 3.5 V behind 90 ohm (TI LS typical curves: 3.4 V at -0.4 mA,
#     about 2.9 V at -7 mA), low level 0 V behind 30 ohm
#   - EPROM high level 3.4 V into the 20k/10k ladder (as MAME); MB88 output
#     high 4 V (52XX/54XX DACs, as MAME)
#   - LM324 outputs swing 0 to 3.5 V on 5 V: -2 V to +1.5 V around VREF
import numpy as np
from scipy import signal

FS = 192000.0
QC = 24          # coefficient fraction bits
QS = 21          # signal fraction bits (filters)
QN = 20          # signal fraction bits (WSG nodes)
RON66 = 470.0
RON51 = 470.0
VREF = 2.0
VEPROM = 3.4
LS_VH, LS_RH, LS_RL = 3.5, 90.0, 30.0


def par(*r):
    return 1.0 / sum(1.0 / x for x in r)


def det(m):
    # determinant of a matrix of polynomials (numpy coefficient arrays)
    n = len(m)
    if n == 1:
        return m[0][0]
    d = np.zeros(1)
    for j in range(n):
        sub = [row[:j] + row[j + 1:] for row in m[1:]]
        t = np.polymul(m[0][j], det(sub))
        d = np.polyadd(d, t if j % 2 == 0 else -t)
    return d


def mfb_bp(r1, r2, r3, c1, c2):
    # multiple feedback band-pass: r1 input, r2 to ground, r3 feedback,
    # c1 node to output, c2 node to inverting input
    g = 1 / r1 + 1 / r2
    b = [0, -1 / (r1 * c1), 0]
    a = [1, (c1 + c2) / (c1 * c2 * r3), g / (c1 * c2 * r3)]
    return b, a


def mfb_hp(r1, r2, c1, c2, c3):
    # multiple feedback high-pass: c1 input, r1 to ground, c3 node to output,
    # c2 node to inverting input, r2 feedback
    b = [-c1 / c3, 0, 0]
    a = [1, (c1 + c2 + c3) / (c2 * c3 * r2), 1 / (r1 * r2 * c2 * c3)]
    return b, a


def chanl4():
    # sheet 9A: 52XX DAC (Thevenin rd) with C35 to ground, R155 and C36 in
    # series to node B, C38 to ground, R156 to the output, R157 to the
    # inverting input, C37 from the inverting input to the output
    rd = par(10e3, 22e3, 47e3, 100e3)
    c35, r155, c36, c38, r156, r157, c37 = 22e-9, 82e3, 4.7e-9, 4.7e-9, 47e3, 47e3, 1e-9
    P = lambda k, c=0.0: np.array([c, k])        # c*s + k
    A = [[P(1 / rd + 1 / r155, c35), P(-1 / r155), P(0), P(0)],
         [P(-1 / r155), P(1 / r155, c36), P(0, -c36), P(0)],
         [P(0), P(0, -c36), P(1 / r156 + 1 / r157, c36 + c38), P(-1 / r156)],
         [P(0), P(0), P(1 / r157), P(0, c37)]]
    bv = [P(1 / rd), P(0), P(0), P(0)]
    num = np.trim_zeros(det([row[:3] + [bv[i]] for i, row in enumerate(A)]), 'f')
    den = np.trim_zeros(det(A), 'f')
    return num / den[0], den / den[0]


def disc(b, a):
    bz, az = signal.bilinear(b, a, FS)
    return bz / az[0], az / az[0]


def q(x, bits):
    return int(round(x * (1 << bits)))


def resp(b, a, f):
    z = np.exp(1j * 2 * np.pi * f / FS)
    return abs(np.polyval(b[::-1], 1 / z) / np.polyval(a[::-1], 1 / z))


RDAC54 = par(47e3, 22e3, 10e3, 4.7e3)


def make_sections():
    sec = []   # (name, b, a, clip)
    sec.append(("engine band-pass 1 (R169 R174 R170 C39 C40)", *disc(*mfb_bp(220e3, 33e3, 390e3, 0.01e-6, 0.01e-6)), True))
    sec.append(("engine band-pass 2 (R246 R183 R179 C42 C43)", *disc(*mfb_bp(150e3, 22e3, 330e3, 4.7e-9, 4.7e-9)), True))
    sec.append(("engine high-pass (C45 R192 C44 C82 R187)", *disc(*mfb_hp(75e3, 330e3, 1e-9, 1e-9, 1e-9)), True))
    sec.append(("CHANL1 band-pass (R121 R125 R122 C27 C28)", *disc(*mfb_bp(RDAC54 + 22e3, 12e3, 120e3, 2.2e-9, 2.2e-9)), True))
    sec.append(("CHANL2 band-pass (R133 R137 R134 C29 C30)", *disc(*mfb_bp(RDAC54 + 15e3, 15e3, 120e3, 22e-9, 22e-9)), True))
    sec.append(("CHANL3 band-pass (R139 R143 R140 C33 C34)", *disc(*mfb_bp(RDAC54 + 22e3, 22e3, 180e3, 47e-9, 47e-9)), True))
    bz, az = disc(*chanl4())
    sos = signal.tf2sos(bz, az, pairing='nearest')
    # the first section takes unity gain at 1 kHz, the op-amp section the rest
    s0, s1 = sos[0].copy(), sos[1].copy()
    g = resp(s0[:3], s0[3:], 1000.0)
    s0[:3] /= g
    s1[:3] *= g
    sec.append(("CHANL4 network, poles 1-2 (C35 R155 C36 C38 R156 R157 C37)", s0[:3], s0[3:], False))
    sec.append(("CHANL4 network, poles 3-4, op-amp 9FB", s1[:3], s1[3:], True))
    return sec


SECTIONS = make_sections()

# ---- WSG: wave DAC (11E outputs into R85 R84 R83 R81, bit 0..3) and nodes
WAVE_R = [2200.0, 1000.0, 470.0, 220.0]
GAIN_R = [47e3, 22e3, 10e3, 4.7e3]                       # R64 R63 R62 R61, bit 0..3
C_NODE = 0.01e-6
R_LOAD = 10e3                                            # R175 R185 R195 R202 to VREF
DT = 8 / 6.144e6                                         # WSG node step: 8 pixels
CHANL_RS = 470 + RON51                                   # R123/R135/R141/R153 + 4051


def wave_src(n):
    # Thevenin of the loaded LS273 outputs, + R82 1k + 4051: (V - VREF, R)
    g = [1 / (WAVE_R[i] + (LS_RH if n >> i & 1 else LS_RL)) for i in range(4)]
    v = sum(g[i] * (LS_VH if n >> i & 1 else 0.0) for i in range(4)) / sum(g)
    return v - VREF, 1 / sum(g) + 1000 + RON51


def dac4(n, r, vh=4.0):
    gs = [1 / x for x in r]
    return vh * sum(gs[i] for i in range(4) if n >> i & 1) / sum(gs) - VREF


def ch_v(n):
    return dac4(n, [47e3, 22e3, 10e3, 4.7e3])


def sp_v(n):
    return dac4(n, [100e3, 47e3, 22e3, 10e3])


def gain_g(n):
    return sum(1 / (GAIN_R[i] + RON66) for i in range(4) if n >> i & 1)


# ---- engine: R-2R ladder 12E/12F (sheet 9B). D7..D1 through 20k (R207 ...
# R219), D0 through 27k (R220) to the same node as D1, 10k rungs, no
# termination; the top node goes to the virtual ground of 12M (at VREF).
# Returns 10k x the current into the virtual ground for unit leg voltages.
def ladder_weights():
    legs = [20e3] * 7 + [27e3]          # D7 .. D0

    def isc(vs):
        n = 7
        G = np.zeros((n, n))
        b = np.zeros(n)

        def add(i, j, g):
            G[i, i] += g
            if j is not None:
                G[j, j] += g
                G[i, j] -= g
                G[j, i] -= g
        for i in range(6):
            add(i, i + 1, 1 / 10e3)
        for k in range(7):
            add(k, None, 1 / legs[k])
            b[k] += vs[k] / legs[k]
        add(6, None, 1 / legs[7])
        b[6] += vs[7] / legs[7]
        v = np.concatenate([[0], np.linalg.solve(G[1:, 1:], b[1:])])
        return (vs[0] / legs[0] + v[1] / 10e3) * 10e3
    w = [isc([1.0 if k == j else 0.0 for k in range(8)]) for j in range(8)]
    return w[::-1]                       # bit 0 .. bit 7


ENG_W = ladder_weights()


def eng_v(code):
    # 10k x current into 12M's virtual ground, legs at 0 or VEPROM, node at VREF
    return sum(ENG_W[i] * ((VEPROM if code >> i & 1 else 0.0) - VREF) for i in range(8))


# engine gain stage: Rf = R165 + R166..R168 shorted by 4066 when the XSON bit is 0
def eng_gain(slot):
    rs = [(1000, slot & 1), (2200, slot >> 1 & 1), (4700, slot >> 2 & 1)]
    rf = 2200 + sum(r if on else par(r, RON66) for r, on in rs)
    return rf / 10e3


# engine mix: R171 4.7k, R178 7.5k, R188 10k into ENGSND, loaded by the four 15k
# inputs of sheet 10A (R172 R184 R193 R201) at the virtual ground
GMIX = [1 / 4.7e3, 1 / 7.5e3, 1 / 10e3]
GTOT = sum(GMIX) + 4 / 15e3
ENG_MIX = [x / GTOT for x in GMIX]
# output amplifiers 12J (sheet 10A): SOUND n = -(47k/10k GAIN n + 47k/15k ENGSND)
AMP_G = 47 / 10
AMP_E = 47 / 15


# MAC jobs of jtpole_snd_ana, coefficients per step (Q24)
def jobs():
    j = [["eng_g"]]                                       # 0: engine gain stage
    for (_, b, a, _) in SECTIONS:                         # 1-8: filter sections
        j.append([b[0], b[1], b[2], -a[1], -a[2]])
    j.append(ENG_MIX)                                     # 9: ENGSND
    for _ in range(4):                                    # 10-13: SOUND1-4
        j.append([-AMP_G / 2, -AMP_G / 2, -AMP_E])
    return j


def sv(v, w):
    return ("-" if v < 0 else " ") + "%d'sd%d" % (w, abs(v))


def gen():
    hdr = ["/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez",
           " * SPDX-License-Identifier: GPL-3.0-or-later",
           " * Date: 28-11-2026 */", "",
           "// Generated by doc/sndcoef.py. Do not edit", ""]
    o = list(hdr)
    o.append("// Coefficients of the multiply-accumulate jobs of jtpole_snd_ana and the")
    o.append("// engine DAC (Q%d coefficients, Q%d volts relative to VREF)" % (QC, QS))
    o.append("module jtpole_sndcoef(")
    o.append("    input      [ 6:0] op,       // {job, step}")
    o.append("    input      [ 2:0] eng_slot, // XSON[5:3]")
    o.append("    output reg signed [26:0] coef,")
    o.append("    input      [ 7:0] eng_code, // engine ROM byte")
    o.append("    output     signed [26:0] eng_v,    // 10k x ladder current into 12M")
    o.append("    output     signed [26:0] vmax,     // LM324 swing around VREF")
    o.append("    output     signed [26:0] vmin")
    o.append(");")
    o.append("")
    o.append("assign vmax = %s;" % sv(q(1.5, QS), 27))
    o.append("assign vmin = %s;" % sv(q(-2.0, QS), 27))
    o.append("// ladder weights (bit 0..7): %s" % " ".join("%.5f" % w for w in ENG_W))
    off = q(-VREF * sum(ENG_W), QS)
    terms = " +\n               ".join("(eng_code[%d] ? %s : 27'sd0)" % (i, sv(q(ENG_W[i] * VEPROM, QS), 27)) for i in range(8))
    o.append("assign eng_v = %s +\n               %s;" % (sv(off, 27), terms))
    o.append("")
    o.append("always @* begin")
    o.append("    if( op[6:3]==4'd0 ) begin")
    o.append("        case( eng_slot ) // -Rf/10k of the engine gain stage")
    for s in range(8):
        o.append("            3'd%d: coef = %s; // %.4f" % (s, sv(q(-eng_gain(s), QC), 27), eng_gain(s)))
    o.append("        endcase")
    o.append("    end else begin")
    o.append("        case( op )")
    names = ["engine gain stage"] + [s[0] for s in SECTIONS] + ["ENGSND mix"] + ["SOUND%d amplifier" % i for i in range(1, 5)]
    for ji, cs in enumerate(jobs()):
        if ji == 0:
            continue
        extra = ""
        if 1 <= ji <= 8:
            b, a = SECTIONS[ji - 1][1], SECTIONS[ji - 1][2]
            extra = ". |H| 100/300/1k/3k/10k Hz: " + " ".join("%.3f" % resp(b, a, f) for f in (100, 300, 1000, 3000, 10000))
        o.append("            // job %d: %s%s" % (ji, names[ji], extra))
        for k, c in enumerate(cs):
            v = q(c, QC)
            assert abs(v) < (1 << 26), (ji, c)
            o.append("            7'o%02o: coef = %s;" % (ji * 8 + k, sv(v, 27)))
    o.append("            default: coef = 27'sd0;")
    o.append("        endcase")
    o.append("    end")
    o.append("end")
    o.append("")
    o.append("endmodule")
    open("hdl/jtpole_sndcoef.v", "w").write("\n".join(o) + "\n")

    o = list(hdr)
    o.append("// 4-bit lookups of jtpole_snd_ana: DAC voltages relative to VREF (Q%d)," % QN)
    o.append("// source and gain node conductances (uS) and node steps dt/C x G (Q16)")
    o.append("module jtpole_sndlut(")
    o.append("    input      [ 3:0] n,")
    o.append("    output reg signed [25:0] wave_v,   // wave DAC open circuit")
    o.append("    output reg        [10:0] wave_g,   // wave DAC + R82 + 4051 conductance")
    o.append("    output reg signed [25:0] ch_v,     // 54XX DAC")
    o.append("    output reg signed [25:0] sp_v,     // 52XX DAC")
    o.append("    output reg        [ 9:0] gain_g,   // gain node branch conductance")
    o.append("    output reg        [15:0] gain_k    // the same times dt/C")
    o.append(");")
    o.append("")
    o.append("always @* begin")
    o.append("    case( n )")
    for n in range(16):
        wv, wr = wave_src(n)
        o.append("        4'd%-2d: begin wave_v = %s; wave_g = 11'd%d; ch_v = %s; sp_v = %s; gain_g = 10'd%d; gain_k = 16'd%d; end" % (
            n, sv(q(wv, QN), 26), round(1e6 / wr), sv(q(ch_v(n), QN), 26), sv(q(sp_v(n), QN), 26),
            round(gain_g(n) * 1e6), q(gain_g(n) * DT / C_NODE, 16)))
    o.append("    endcase")
    o.append("end")
    o.append("")
    o.append("endmodule")
    open("hdl/jtpole_sndlut.v", "w").write("\n".join(o) + "\n")


# fixed values used by jtpole_snd_ana (localparams there, checked here)
GS_CHANL = round(1e6 / CHANL_RS)
K_LOAD = q(DT / (R_LOAD * C_NODE), 16)

if __name__ == "__main__":
    gen()
    for i, (name, b, a, clip) in enumerate(SECTIONS):
        print(i, name, "poles |z|", " ".join("%.5f" % abs(x) for x in np.roots(a)))
    print("GS_CHANL = %d uS, K_LOAD = %d (localparams in jtpole_snd_ana.v)" % (GS_CHANL, K_LOAD))
    for n in (0, 8, 15):
        print("wave %2d: V-VREF %.3f V, Rs %.0f ohm" % ((n,) + wave_src(n)))
