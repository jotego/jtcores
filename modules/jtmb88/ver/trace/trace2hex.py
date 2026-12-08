#!/usr/bin/env python3
# Converts a MAME trace of an MB88xx MCU (written by trace5x.lua) into the
# record file read by test.v. usage: trace2hex.py <trace.log> <records.txt>
#
# Output, one line per instruction, hexadecimal fields:
#   cyc addr a x y si pio flags th tl sb k r irq tc
# cyc counts machine cycles from the first record. flags holds ST, ZF, CF,
# VF, SF (bits 0-4) before the instruction runs.
#
# Inputs are rebuilt from what the program read, one instruction at a time:
# - INK and IN: the accumulator of the next line is the value read
# - TSTR and TSTD: ST of the next line is the inverted line level. When an
#   interrupt is taken right after the test, ST is lost and the bit keeps its
#   previous value
# - each input keeps its last known value between reads
# - irq is the IF flag (IRQ pin level when the instruction starts)
# - tc marks a TC falling edge: TH:TL changed in counter mode (PIO bit 6 on,
#   bit 7 off) without a TATH/TATL
import sys, re

PAT = re.compile(r'^(\d+) ([0-9A-F]{2}) ([0-9A-F]{2}) ([0-9A-F]) ([0-9A-F]) ([0-9A-F]) ([0-9A-F]) '
                 r'([0-9A-F]{2}) ([0-9A-F]{2}) ([0-9A-F]) ([0-9A-F]) ([0-9A-F]) ([0-9A-F]+): (\S+)\s*(.*)$')

def main():
    src, dst = sys.argv[1], sys.argv[2]
    recs = []
    irq_after = set()       # records followed by an interrupt entry
    with open(src) as f:
        for line in f:
            m = PAT.match(line)
            if not m:
                if 'interrupted' in line and recs:
                    irq_after.add(len(recs)-1)
                continue
            g = m.groups()
            addr = (int(g[1], 16) << 6) | int(g[2], 16)
            if addr != int(g[12], 16):
                sys.exit('address mismatch: ' + line)
            recs.append([int(g[0])] + [addr] + [int(v, 16) for v in g[3:12]] + [g[13], g[14]])
    if not recs:
        sys.exit('no records')
    k, r = 0, 0
    st = dict(reads=0, lost=0, tc=0, irq=len(irq_after))
    c0 = recs[0][0]
    with open(dst, 'w') as out:
        for i, (cyc, addr, a, x, y, si, pio, fl, th, tl, sb, mn, arg) in enumerate(recs):
            if i+1 < len(recs):
                nxt = recs[i+1]
                if mn == 'INK':
                    k = nxt[2]; st['reads'] += 1
                elif mn == 'IN':
                    p = y & 3
                    r = (r & ~(0xf << 4*p)) | (nxt[2] << 4*p); st['reads'] += 1
                elif mn in ('TSTR', 'TSTD'):
                    bit = y if mn == 'TSTR' else 8 + (int(arg.strip('#$'), 16) & 3)
                    if i in irq_after:
                        st['lost'] += 1
                    else:
                        r = (r & ~(1 << bit)) | (((nxt[7] & 1) ^ 1) << bit); st['reads'] += 1
            tc = 0
            if i > 0:
                p = recs[i-1]
                if (p[8], p[9]) != (th, tl) and p[11] not in ('TATH', 'TATL') and (p[6] & 0xc0) == 0x40:
                    tc = 1; st['tc'] += 1
            out.write('%x %x %x %x %x %x %x %x %x %x %x %x %x %x %x\n' % (
                cyc-c0, addr, a, x, y, si, pio, fl & 0x1f, th, tl, sb, k, r, (fl >> 5) & 1, tc))
    print('%d records' % len(recs), st)

main()
