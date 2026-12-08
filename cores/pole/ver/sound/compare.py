#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
# SPDX-License-Identifier: GPL-3.0-or-later
# Compares a jtpole_sound replay (run.sh) with the MAME run that produced the
# stimulus. usage: compare.py <run dir> <mame.wav> <snd.txt> [artifact dir]
# snd.txt.52 and snd.txt.54 (mksnd.py with an MCU=1 log) must sit next to
# snd.txt. Checks, all of them pass/fail:
#   1. neither output is silent
#   2. WSG: the accumulator of every voice advances by 792 x frequency per frame
#   3. engine: ADCLK pulses equal a Python model of the two 7497 (exact,
#      cumulative)
#   4. 52XX/54XX: the DAC inputs of the RTL equal MAME's MCU outputs (timed
#      from the IOSEL release, 24 ticks per MCU cycle), and the CHANL1-4
#      filter outputs follow a floating point model of the sheet 9A filters
#      fed with MAME's values, frame by frame within 1 dB
#   5. WSG nodes: RMS and mean of GAIN1-4 in steady stretches against a
#      floating point model of the node network (sheet 7B), within 0.3 dB / 5 mV
#   6. pitch: isolated WSG voices and the engine against MAME's WAV
#   7. events: onsets of the RTL mix against MAME's
# and reports levels, clipping and output level.
import os
import sys
import wave
import numpy as np
from scipy import signal

HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "doc"))
import sndcoef as sc  # noqa: E402

run, wavf, stim = sys.argv[1:4]
art = sys.argv[4] if len(sys.argv) > 4 else None
SR = 48000
TPF = 101376                       # ticks (pixels) per frame
SPF = TPF / 128                    # 792 samples per frame
NCOL = 16
res = {}
fails = []


def check(name, ok):
    res["check_" + name] = bool(ok)
    if not ok:
        fails.append(name)


d = np.fromfile(run + "/snd.raw", dtype="<i2").reshape(-1, NCOL)
v = d[:, :15].astype(float) / 8192.0
snd_l, snd_r = v[:, 0], v[:, 1]
sound = v[:, 2:6].T
node = v[:, 6:10].T
es = v[:, 10]
chanl = v[:, 11:15].T
dacs = d[:, 15].astype(np.int64) & 0xffff
dac_rtl = [(dacs >> 8) & 15, (dacs >> 4) & 15, dacs & 15, (dacs >> 12) & 15]   # CHANL1..4
w = wave.open(wavf)
m = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).reshape(-1, w.getnchannels()).astype(float) / 32768
mame_l = m[:, 0] + m[:, 2]
n = min(len(snd_l), len(mame_l))
mame_l = mame_l[:n]
print("samples %d (%.1f s)" % (n, n / SR))


def rms(x):
    return float(np.sqrt(np.mean(x * x))) if len(x) else 0.0


def db(x):
    return 20 * np.log10(max(x, 1e-12))


# ---- 1. silence
res["rms_rtl"], res["rms_mame"] = rms(snd_l[:n]), rms(mame_l)
print("1. RMS left: RTL %.4f V, MAME %.4f FS" % (res["rms_rtl"], res["rms_mame"]))
check("not_silent", res["rms_rtl"] > 1e-3 and res["rms_mame"] > 1e-3)

# ---- stimulus
ev = [tuple(map(int, l.split())) for l in open(stim)]
nf = int(n / SPF)
frame_t = {}
regs = [0] * 64
st = {"freq": np.zeros((nf + 2, 8), int), "gain": np.zeros((nf + 2, 8, 4), int),
      "sel": np.zeros((nf + 2, 8), int), "b02": np.zeros((nf + 2, 8), int),
      "xs": np.zeros(nf + 2, int), "xo": np.zeros(nf + 2, int), "cl": np.zeros(nf + 2, int)}
xchg = []          # (tick, xsound, xson) as the bench applies them
cl = xsv = xov = 0
rel = None
for t, k, a, b in ev:
    if k == 7:
        if a > nf + 1:
            break
        frame_t[a] = t
        for vv in range(8):
            st["freq"][a, vv] = regs[vv * 4] | regs[vv * 4 + 1] << 8
            st["gain"][a, vv] = [regs[0x23 + vv * 4] >> 4, regs[vv * 4 + 2] >> 4, regs[vv * 4 + 3] >> 4, regs[vv * 4 + 3] & 15]
            st["sel"][a, vv] = regs[0x23 + vv * 4] & 15
            st["b02"][a, vv] = regs[vv * 4 + 2]
        st["xs"][a], st["xo"][a], st["cl"][a] = xsv, xov, cl
    elif k == 8:
        regs[a] = b
    elif k == 2 and a == 1 and b == 1 and rel is None:
        rel = t
    elif k == 2 and a == 2:
        cl = b
        if not cl:
            xsv = xov = 0
            xchg.append((t, xsv, xov))
    elif k == 9 and cl:
        xsv = b & 63
        xchg.append((t, xsv, xov))
    elif k == 10 and cl:
        xov = b & 63
        xchg.append((t, xsv, xov))

# ---- 2. WSG accumulators
fr = np.loadtxt(run + "/frames.txt", dtype=np.int64)
ok = bad = 0
for i in range(1, len(fr)):
    for vv in range(8):
        adv, fq = fr[i, 4 + 3 * vv], fr[i, 5 + 3 * vv]
        if fq == 0 or fr[i - 1, 5 + 3 * vv] != fq:
            continue
        # bits 23-20 also get byte +2: compare bits 19-0. The frame mark can
        # move one scan: allow +-fq
        dif = abs((adv - 792 * fq + (1 << 19)) % (1 << 20) - (1 << 19))
        ok, bad = (ok + 1, bad) if dif <= fq else (ok, bad + 1)
res["wsg_frames"], res["wsg_frame_errors"] = ok, bad
print("2. WSG accumulator advance = 792 x frequency: %d voice-frames, %d errors" % (ok, bad))
check("wsg_accumulators", ok > 500 and bad == 0)


# ---- 3. engine pulses, exact model of the two 7497
def gate_table():
    tbl = np.zeros((64, 64), bool)         # [count, rate]
    for c in range(64):
        sel = [c & 1 == 0] + [(c & ((1 << j) - 1)) == (1 << j) - 1 and not (c >> j) & 1 for j in range(1, 6)]
        for r in range(64):
            # sel[j] picks rate bit 5-j
            tbl[c, r] = any(sel[j] and r >> (5 - j) & 1 for j in range(6))
    return tbl


GT = gate_table()
nper = (frame_t[max(frame_t)] // 32) + 2
per_tick = np.arange(nper) * 32 + 31                # cen16 pixels
xs_t = np.zeros(nper, int)
xo_t = np.zeros(nper, int)
for (t, a, b) in xchg:
    i0 = int(np.searchsorted(per_tick, t))            # periods sampled at or after the change
    xs_t[i0:], xo_t[i0:] = a, b
hi = np.arange(nper) % 64
lo = (np.arange(nper) // 64) % 64
pulse = GT[hi, xo_t] | ((hi == 63) & GT[lo, xs_t & 62])
cum = np.concatenate([[0], np.cumsum(pulse)])
eok = ebad = 0
cum_rtl = 0
for i in range(len(fr)):
    f = fr[i, 0]
    cum_rtl += fr[i, 1]
    if i == 0 or f not in frame_t:
        continue
    T = frame_t[f]
    # the bench reports the frame at the start of pixel T, before the cen16
    # of that pixel: count the periods that end before T
    cm = cum[np.searchsorted(per_tick, T)]
    if cm == cum_rtl:
        eok += 1
    else:
        ebad += 1
        if ebad < 4:
            print("   frame %d: RTL %d pulses since reset, model %d" % (f, cum_rtl, cm))
res["eng_frames"], res["eng_frame_errors"] = eok, ebad
print("3. engine ADCLK pulses = 7497 model (cumulative, exact): %d frames, %d errors" % (eok, ebad))
check("engine_pulses", eok > 1000 and ebad == 0)

# ---- 4. 52XX/54XX against MAME's MCU outputs
w52 = [tuple(map(int, l.split())) for l in open(stim + ".52") if l.strip()]
w54 = [tuple(map(int, l.split())) for l in open(stim + ".54") if l.strip()]
writes = [[], [], [], []]      # CHANL1..4: (tick, value)
for val, cyc in w52:
    writes[3].append((rel + cyc * 24, val & 15))
for kk, a, val, cyc in w54:
    if kk == 0:
        writes[2 if a == 0 else 1].append((rel + cyc * 24, val & 15))  # out0 = CHANL3, out1 = CHANL2
    elif a == 1:
        writes[0].append((rel + cyc * 24, val & 15))                  # out2 = CHANL1


def stepfun(wr, ticks, init=15):
    # MB88 outputs are high while the MCU is in reset
    if not wr:
        return np.full(len(ticks), init)
    tt = np.array([x[0] for x in wr])
    vv_ = np.array([x[1] for x in wr])
    idx = np.searchsorted(tt, ticks, side="right") - 1
    return np.where(idx >= 0, vv_[np.maximum(idx, 0)], init)


# value changes of each output, in order: RTL (dac.txt) against MAME, with
# the time offset of every matched change
import difflib
rtl_w = [[], [], [], []]
for l in open(os.path.join(run, "dac.txt")):
    t, c, val = map(int, l.split())
    rtl_w[c - 1].append((t, val))
tend = n * 128
seqres = []
for c in range(4):
    def changes(wr):
        out, last = [], None
        for t, val in wr:
            if t >= tend:
                break
            if val != last:
                out.append((t, val))
                last = val
        return out
    mc = changes(writes[c])
    rc = [x for x in changes(rtl_w[c]) if x[0] >= (mc[0][0] - TPF if mc else 0)]   # skip the reset level
    sm = difflib.SequenceMatcher(None, [x[1] for x in rc], [x[1] for x in mc], autojunk=False)
    offs = []
    for blk in sm.get_matching_blocks():
        for k in range(blk.size):
            offs.append(mc[blk.b + k][0] - rc[blk.a + k][0])
    offs = np.array(offs) if offs else np.zeros(1)
    seqres.append((len(rc), len(mc), round(sm.ratio(), 4), int(np.median(offs)), int(np.percentile(np.abs(offs), 99)),
                   (rc[1][0] - mc[1][0]) if len(rc) > 1 and len(mc) > 1 else 0))
res["dac_changes"] = seqres
print("4a. 52XX/54XX output changes per CHANL1-4 (RTL, MAME, sequence ratio, median MAME-RTL ticks, "
      "99 % |offset|, RTL-MAME time of the first change after reset):")
for c, r_ in enumerate(seqres):
    print("    CHANL%d %s" % (c + 1, r_))


def dac_ok(r_):
    # deterministic streams: same sequence, changes within one frame. Noise
    # (54XX type C, CHANL1 here): the MCU's random sequence drifts from MAME's
    # with the command timing, so only the start and the change rate are checked
    if r_[2] >= 0.98:
        return r_[4] < TPF
    return abs(r_[5]) < TPF and 0.75 <= r_[0] / max(r_[1], 1) <= 1.33
check("dac_streams", all(dac_ok(r_) for r_ in seqres if r_[1] > 0))

# floating point model of the CHANL filters (192 kHz), fed with the RTL's own
# DAC changes (strict: checks the mapping and the filters) and with MAME's
# (envelope correlation: checks the sounds against MAME)
t192 = np.arange(n * 4) * 32 + 16


def df1_clip(b_, a_, x):
    # direct form I with the op-amp clipping inside the recursion, as the RTL.
    # Runs linear (lfilter) and redoes the stretches that clip sample by sample
    y = signal.lfilter(b_, a_, x)
    if not np.any((y > 1.5) | (y < -2.0)):
        return y
    y = y.tolist()
    xl = x.tolist()
    b0, b1, b2 = b_
    a1, a2 = a_[1], a_[2]
    x1 = x2 = y1 = y2 = 0.0
    for i in range(len(xl)):
        x0 = xl[i]
        v = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        v = 1.5 if v > 1.5 else -2.0 if v < -2.0 else v
        y[i] = v
        x2, x1, y2, y1 = x1, x0, y1, v
    return np.array(y)


def chanl_model(c, wr):
    mm = stepfun(wr, t192)
    x = np.array([sc.ch_v(q_) if c < 3 else sc.sp_v(q_) for q_ in range(16)])[mm]
    if c < 3:
        _, b_, a_, _ = sc.SECTIONS[3 + c]
        y = df1_clip(b_, a_, x)
    else:
        y = signal.lfilter(sc.SECTIONS[6][1], sc.SECTIONS[6][2], x)
        y = df1_clip(sc.SECTIONS[7][1], sc.SECTIONS[7][2], y)
    return y[::4]


k_ = int(SPF)
nfr = n // k_


def fenv(x):
    return np.sqrt(np.mean(x[:nfr * k_].reshape(nfr, k_) ** 2, axis=1))


env_ch = []
cor_ch = []
for c in range(4):
    er = fenv(chanl[c])
    ym = chanl_model(c, rtl_w[c])
    clipf = np.zeros(nfr, bool)
    em = fenv(ym)
    act = (em > 0.01) & ~clipf
    idle = (em < 0.001) & ~clipf
    dd = np.abs(20 * np.log10((er[act] + 1e-9) / (em[act] + 1e-9)))
    env_ch.append((int(act.sum()), round(float(np.mean(dd <= 1.0)), 4) if act.any() else None,
                   int(np.sum(er[idle] > 0.002))))
    emm = fenv(chanl_model(c, writes[c]))
    am = (emm > 0.01) | (er > 0.01)
    cor_ch.append(round(float(np.median(np.abs(20 * np.log10((er[am] + 1e-4) / (emm[am] + 1e-4))))), 2)
                  if am.sum() > 10 else None)
res["chanl_env"], res["chanl_corr_mame"] = env_ch, cor_ch
print("4b. CHANL1-4 against the model fed by the RTL DACs (active frames, fraction within 1 dB, "
      "idle frames with output): %s" % env_ch)
print("    median |level difference| per active frame against the model fed by MAME's outputs (dB): %s" % cor_ch)
check("chanl_envelopes", all((x[1] is None or x[1] >= (0.98 if x[0] >= 20 else 0.5)) and x[2] == 0 for x in env_ch)
      and sum(1 for x in env_ch if x[0] > 50) >= 3)
check("chanl_vs_mame", all(x is None or x <= 1.5 for x in cor_ch) and sum(1 for x in cor_ch if x is not None) >= 3)

# 4c. no DC left: where a DAC input stays constant for 60 frames, the filter
# output must be exactly 0 after the first 40 frames (truncation towards 0)
dcres = []
for c in range(4):
    tt = [x[0] for x in rtl_w[c] if x[0] < tend]
    edges_ = [0] + tt + [tend]
    zs = tot = 0
    for a, b in zip(edges_[:-1], edges_[1:]):
        if b - a >= 60 * TPF:
            s0_, s1_ = (a + 40 * TPF) // 128, b // 128
            seg = d[s0_:s1_, 11 + c]
            zs += int(np.sum(seg == 0))
            tot += len(seg)
    dcres.append((tot, round(zs / tot, 4) if tot else None))
res["chanl_zero"] = dcres
print("4c. CHANL1-4 exactly 0 in steady stretches (samples, fraction): %s" % dcres)
check("chanl_no_dc", all(x[1] is None or x[1] >= 0.999 for x in dcres) and any(x[0] for x in dcres))

# ---- 5. WSG nodes against a model
rom = open(os.path.join(run, "polepos.rom"), "rb").read()
prom = [b & 15 for b in rom[8 + 0x3F040:8 + 0x3F140]]
KL = sc.DT / (sc.R_LOAD * sc.C_NODE)


def const_regs(f0, f1):
    return all((st["freq"][f] == st["freq"][f0]).all() and (st["gain"][f] == st["gain"][f0]).all()
               and (st["sel"][f] == st["sel"][f0]).all() and (st["b02"][f] == st["b02"][f0]).all()
               for f in range(f0, f1))


def node_model(f0, nfr_):
    # starts from the RTL nodes and accumulators at the frame mark of f0
    T0 = frame_t[f0]
    T0 -= T0 % 8
    fq = st["freq"][f0 + 1]
    inc = (fq + (st["b02"][f0 + 1] << 16)) & 0xffffff
    row = fr[np.where(fr[:, 0] == f0)[0][0]]
    acc0 = np.array([row[6 + 3 * vv] for vv in range(8)], np.int64)
    s_snap = T0 // 128
    y = node[:, T0 // 128].copy()
    gains = st["gain"][f0 + 1]
    sels = st["sel"][f0 + 1]
    G = np.array([[sc.gain_g(int(gains[vv, i])) for i in range(4)] for vv in range(8)])
    out = []
    for p in range(T0, T0 + nfr_ * TPF, 8):
        slot = (p % 128) // 16
        vv = (slot - 1) % 8
        s = p // 128 if slot >= 1 else p // 128 - 1
        if sels[vv] & 8:
            vs, rs = chanl[sels[vv] & 3][p // 128], sc.CHANL_RS
        else:
            upd = s_snap if (s_snap * 128 + 16 * vv + 11) < T0 else s_snap - 1
            acc = (acc0[vv] + (s - upd) * inc[vv]) & 0xffffff
            vs, rs = sc.wave_src(prom[(sels[vv] & 7) * 32 + ((acc >> 15) & 31)])
        g = G[vv]
        vx = (vs / rs + (g * y).sum()) / (1 / rs + g.sum())
        y = y + sc.DT / sc.C_NODE * g * (vx - y) - KL * y
        if p % 128 == 0:
            out.append(y.copy())
    return T0 // 128, np.array(out).T


node_res = []
cands = []
for f0 in range(250, nf - 25):
    act = [vv for vv in range(8) if st["gain"][f0 + 1, vv].any() and st["freq"][f0 + 1, vv] and not st["sel"][f0 + 1, vv] & 8]
    if not act or f0 not in frame_t or not st["cl"][f0 + 1]:
        continue
    if const_regs(f0 + 1, f0 + 14):
        cands.append((f0, any(st["gain"][f0 + 1, vv, 0] != st["gain"][f0 + 1, vv, 2] for vv in act)))
# two stretches where GAIN1 and GAIN3 differ most, then one more
score = {f0: sum(abs(int(st["gain"][f0 + 1, vv, 0]) - int(st["gain"][f0 + 1, vv, 2])) for vv in range(8)
                 if st["freq"][f0 + 1, vv] and not st["sel"][f0 + 1, vv] & 8) for f0, _ in cands}
picked = []
for f0 in sorted(score, key=lambda x: -score[x]):
    if len(picked) >= 2:
        break
    if score[f0] > 0 and all(abs(f0 - p_) > 60 for p_ in picked):
        picked.append(f0)
for f0, _ in cands:
    if len(picked) >= 3:
        break
    if all(abs(f0 - p_) > 60 for p_ in picked):
        picked.append(f0)
nok = True
for f0 in picked:
    s0, ym = node_model(f0, 12)
    a0 = 2 * int(SPF)
    yr = node[:, s0 + a0:s0 + ym.shape[1]]
    ymm = ym[:, a0:a0 + yr.shape[1]]
    for i in range(4):
        sr_, sm_ = float(np.std(yr[i])), float(np.std(ymm[i]))
        mr_, mm_ = float(np.mean(yr[i])), float(np.mean(ymm[i]))
        good = abs(mr_ - mm_) < 0.005 and ((sm_ < 0.005 and sr_ < 0.005) or abs(db(sr_ / max(sm_, 1e-9))) < 0.3)
        nok &= good
        node_res.append((int(f0), i + 1, round(sr_, 4), round(sm_, 4), round(mr_, 4), round(mm_, 4), good))
res["nodes"] = node_res
print("5. WSG nodes in steady stretches (frame, node, RTL std, model std, RTL mean, model mean, ok):")
for r_ in node_res:
    print("   ", r_)
check("wsg_nodes", len(picked) >= 2 and nok)


# ---- 6. pitch
def peak_near(x, fe, tol=0.03):
    N = len(x)
    M = 1 << int(np.ceil(np.log2(N * 8)))
    sp = np.abs(np.fft.rfft(x * np.hanning(N), M))
    f = np.fft.rfftfreq(M, 1 / SR)
    idx = np.where((f > fe * (1 - tol)) & (f < fe * (1 + tol)))[0]
    if len(idx) < 3:
        return None
    i = idx[np.argmax(sp[idx])]
    if sp[i] < 1e-3 * sp.max():
        return None
    a, b, c = np.log(sp[i - 1] + 1e-30), np.log(sp[i] + 1e-30), np.log(sp[i + 1] + 1e-30)
    p = 0.5 * (a - c) / (a - 2 * b + c) if (a - 2 * b + c) != 0 else 0
    return (i + p) * SR / M


def wsg_on(f):
    return st["cl"][f] and any(st["freq"][f, vv] and st["gain"][f, vv].any() and not st["sel"][f, vv] & 8 for vv in range(8))


def eng_on(f):
    return st["cl"][f] and st["xs"][f] & 1


def seg_frames(cond):
    segs, s = [], None
    for f in range(nf):
        if cond(f):
            s = f if s is None else s
        elif s is not None:
            segs.append((s, f))
            s = None
    if s is not None:
        segs.append((s, nf))
    return segs


wsg_mix = sound[0] + sound[2]          # left, before the DC removal
pitch_res = []
for (f0, f1) in seg_frames(lambda f: wsg_on(f) and not eng_on(f)):
    f = f0
    while f < f1:
        g = f + 1
        while g < f1 and const_regs(f, g + 1):
            g += 1
        if g - f >= 8:
            a0, a1 = int((f + 1) * SPF), int((g - 1) * SPF)
            fe = sorted(set(48000 * st["freq"][f, vv] / 2 ** 20 for vv in range(8)
                            if st["freq"][f, vv] and st["gain"][f, vv].any() and not st["sel"][f, vv] & 8))
            for x in fe:
                near = [yy * kk for yy in fe if yy != x for kk in (1, 2, 3)] + [x / 2, x / 3]
                if x < 60 or x > 8000 or any(abs(yy / x - 1) < 0.04 for yy in near):
                    continue
                pr = peak_near(wsg_mix[a0:a1], x, 0.01)
                pm = peak_near(mame_l[a0:a1], x, 0.01)
                if pr and pm:
                    pitch_res.append((f, x, pr, pm))
        f = g
errs = [abs(r_[2] / r_[3] - 1) for r_ in pitch_res]
res["wsg_pitch_n"], res["wsg_pitch_err"] = len(pitch_res), max(errs) if errs else None
print("6a. isolated WSG notes: %d, RTL/MAME max deviation %s" % (len(pitch_res), "%.3f %%" % (100 * max(errs)) if errs else "-"))
for r_ in pitch_res:
    print("    frame %d expected %.2f Hz: RTL %.2f, MAME %.2f" % r_)
check("wsg_pitch", pitch_res and max(errs) < 0.005)
eres = []
esig = es[:n]
for (f0, f1) in seg_frames(lambda f: eng_on(f) and not wsg_on(f)):
    f = f0
    while f + 8 <= f1:
        g = f + 8
        if all(st["xs"][x] == st["xs"][f] and st["xo"][x] == st["xo"][f] for x in range(f, g)):
            a0, a1 = int((f + 1) * SPF), int((g - 1) * SPF)
            nb = 64 * st["xo"][f] + (st["xs"][f] & 62)
            nm = (st["xo"][f] + 1) * 64 + (st["xs"][f] & 62) + 1
            seg = esig[a0:a1]
            sp = np.abs(np.fft.rfft(seg * np.hanning(len(seg))))
            fq_ = np.fft.rfftfreq(len(seg), 1 / SR)
            sp[(fq_ < 40) | (fq_ > 3000)] = 0
            if nb and sp.max() > 0:
                fr_ = peak_near(seg, fq_[np.argmax(sp)], 0.02)
                pm = peak_near(mame_l[a0:a1], fr_ * nm / nb, 0.05) if fr_ else None
                if fr_ and pm:
                    eres.append((f, fr_, pm, nb / nm))
        f = g
eerr = [abs((r_[1] / r_[2]) / r_[3] - 1) for r_ in eres]
res["eng_pitch_n"], res["eng_pitch_err"] = len(eres), max(eerr) if eerr else None
print("6b. engine stretches: %d, (RTL/MAME pitch)/(board/MAME formula) max deviation %s" % (
    len(eres), "%.3f %%" % (100 * max(eerr)) if eerr else "-"))
check("eng_pitch", eres and max(eerr) < 0.005)


# ---- 7. onsets of the mix
def env(x):
    m_ = len(x) // k_
    return np.sqrt(np.mean(x[:m_ * k_].reshape(m_, k_) ** 2, axis=1))


def onsets(e):
    ed = 20 * np.log10(e + 1e-9)
    floor = ed.max() - 45
    out = []
    for i in range(3, len(ed)):
        if ed[i] > floor and ed[i] - ed[i - 3:i].min() >= 12 and (not out or i - out[-1] > 3):
            out.append(i)
    return out


orr, om = onsets(env(snd_l[:n])), onsets(env(mame_l))
r2m = sum(1 for o in orr if min((abs(o - x) for x in om), default=99) <= 1)
m2r = [o for o in om if min((abs(o - x) for x in orr), default=99) > 1]
res["onsets"] = (len(orr), r2m, len(om), len(om) - len(m2r))
print("7. onsets: RTL %d (%d with a MAME onset within one frame), MAME %d (%d matched); unmatched MAME: %s" % (
    len(orr), r2m, len(om), len(om) - len(m2r), m2r[:10]))
check("onsets", orr and r2m >= 0.9 * len(orr) and len(om) - len(m2r) >= 0.8 * len(om))

# ---- levels, clipping, output level
segs = {"engine only": lambda f: eng_on(f) and not wsg_on(f), "WSG music only": lambda f: wsg_on(f) and not eng_on(f)}
lv = {}
for name, cond in segs.items():
    acc_r, acc_m = [], []
    for (f0, f1) in seg_frames(cond):
        if f1 - f0 >= 30:
            acc_r.append(snd_l[int((f0 + 2) * SPF):int((f1 - 2) * SPF)])
            acc_m.append(mame_l[int((f0 + 2) * SPF):int((f1 - 2) * SPF)])
    lv[name] = (rms(np.concatenate(acc_r)) if acc_r else 0, rms(np.concatenate(acc_m)) if acc_m else 0)
    print("level %-15s RTL %.4f V, MAME %.4f FS" % (name, lv[name][0], lv[name][1]))
if all(x[0] and x[1] for x in lv.values()):
    res["eng_wsg_db"] = (db(lv["engine only"][0] / lv["WSG music only"][0]), db(lv["engine only"][1] / lv["WSG music only"][1]))
    print("engine/WSG music: RTL %+.1f dB, MAME %+.1f dB" % res["eng_wsg_db"])
s_i = d[:n, 2:6]
clipped = np.any((s_i <= -16384) | (s_i >= 12288), axis=1)
res["clip_frac"] = float(clipped.mean())
print("output amplifiers at the LM324 swing: %.3f %% of the samples (%d frames)" % (
    100 * res["clip_frac"], len(set((np.where(clipped)[0] / SPF).astype(int)))))
pk = float(np.abs(d[:n, 0:2]).max()) / 32768
res["peak_dbfs"], res["rms_dbfs"] = db(pk), db(rms(d[:n, 0].astype(float) / 32768))
print("output (audio gain 1.0): peak %.1f dBFS, RMS %.1f dBFS" % (res["peak_dbfs"], res["rms_dbfs"]))


# ---- spectra (before = MAME, after = core)
def bands(x):
    N = len(x)
    sp = np.abs(np.fft.rfft(x * np.hanning(N))) ** 2
    f = np.fft.rfftfreq(N, 1 / SR)
    edges = 50 * 2 ** (np.arange(0, 54) / 6)
    return [(np.sqrt(lo_ * hi_), 10 * np.log10(sp[(f >= lo_) & (f < hi_)].sum() + 1e-20)) for lo_, hi_ in zip(edges[:-1], edges[1:])]


if art:
    import json
    for name, cond in (("wsg", lambda f: wsg_on(f) and not eng_on(f)), ("engine", lambda f: eng_on(f) and not wsg_on(f)),
                       ("chanl", lambda f: st["cl"][f] and not eng_on(f) and not wsg_on(f))):
        sg = [s_ for s_ in seg_frames(cond) if s_[1] - s_[0] >= 20]
        if not sg:
            continue
        f0, f1 = max(sg, key=lambda s_: s_[1] - s_[0])
        f1 = min(f1, f0 + 120)
        a0, a1 = int((f0 + 2) * SPF), int((f1 - 2) * SPF)
        br, bm = bands(snd_l[a0:a1]), bands(mame_l[a0:a1])
        mr, mm = max(b[1] for b in br), max(b[1] for b in bm)
        with open("%s/spectrum_%s.csv" % (art, name), "w") as fo:
            fo.write("# frames %d-%d, 1/6 octave bands, dB re strongest band. mame = before, rtl = after\n" % (f0, f1))
            fo.write("hz,mame_db,rtl_db\n")
            for (fc, l1), (_, l2) in zip(bm, br):
                fo.write("%.0f,%.1f,%.1f\n" % (fc, l1 - mm, l2 - mr))
    json.dump(res, open(art + "/compare.json", "w"), indent=1, default=float)
print("FAIL: " + " ".join(fails) if fails else "PASS")
