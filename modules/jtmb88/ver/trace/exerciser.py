#!/usr/bin/env python3
# Writes a 1kB MB88xx program that exercises the instruction set with
# pseudo-random data. It replaces 54xx.bin in a scratch ROM folder so that
# MAME's MB88xx core can act as an oracle for opcodes the Namco programs
# do not use. The internal timer and serial port are never started because
# their prescalers are guesses in MAME (see README.md); everything else is
# fair game. usage: exerciser.py <out.bin> [seed]
import random, sys

ENC1 = {
 'NOP':0x00,'OUTO':0x01,'OUTP':0x02,'OUT':0x03,'TAY':0x04,'TATH':0x05,'TATL':0x06,'TAS':0x07,
 'ICY':0x08,'ICM':0x09,'STIC':0x0a,'X':0x0b,'ROL':0x0c,'L':0x0d,'ADC':0x0e,'AND':0x0f,
 'DAA':0x10,'DAS':0x11,'INK':0x12,'IN':0x13,'TYA':0x14,'TTHA':0x15,'TTLA':0x16,'TSA':0x17,
 'DCY':0x18,'DCM':0x19,'STDC':0x1a,'XX':0x1b,'ROR':0x1c,'ST':0x1d,'SBC':0x1e,'OR':0x1f,
 'SETR':0x20,'SETC':0x21,'RSTR':0x22,'RSTC':0x23,'TSTR':0x24,'TSTI':0x25,'TSTV':0x26,'TSTS':0x27,
 'TSTC':0x28,'TSTZ':0x29,'STS':0x2a,'LS':0x2b,'RTS':0x2c,'NEG':0x2d,'C':0x2e,'EOR':0x2f,'RTI':0x3c }
# base, count of encodings
ENCN = { 'SBIT':(0x30,4),'RBIT':(0x34,4),'TBIT':(0x38,4),'SETD':(0x40,4),'RSTD':(0x44,4),
 'TSTD':(0x48,4),'TBA':(0x4c,4),'XD':(0x50,4),'XYD':(0x54,4),'LXI':(0x58,8),'AI':(0x70,16),
 'LYI':(0x80,16),'LI':(0x90,16),'CYI':(0xa0,16),'CI':(0xb0,16) }
# The K and R0 inputs come from the command latch of the 54XX, which the
# trace cannot time exactly. Outside the interrupt handler the program only
# reads R ports that MAME leaves unconnected (they read as 0).
POOL1 = [k for k in ENC1 if k not in ('RTS','RTI','IN','INK','TSTR')]
POOLN = list(ENCN)

class Asm:
    def __init__(s): s.rom = bytearray(1024); s.pc = 0; s.fix = []
    def b(s, *v):
        for x in v: s.rom[s.pc] = x & 0xff; s.pc += 1
    def jpl(s, tgt=None):
        s.fix.append((s.pc, tgt)); s.b(0x68, 0)
    def call(s, tgt):
        s.b(0x60 | (tgt >> 8), tgt & 0xff)
    def patch(s, at, tgt):
        s.rom[at] = 0x68 | (tgt >> 8); s.rom[at+1] = tgt & 0xff

def rnd_ins(a, r, n):
    for _ in range(n):
        if r.random() < 0.04:       # read an unconnected R port
            a.b(0x80 + r.choice([4,5,6,7,9,10,11,13,14,15]), ENC1[r.choice(['IN','TSTR'])])
        elif r.random() < 0.5:
            a.b(ENC1[r.choice(POOL1)])
        else:
            base, cnt = ENCN[r.choice(POOLN)]
            a.b(base + r.randrange(cnt))

def main():
    out = sys.argv[1]
    r = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
    a = Asm()
    a.b(0x68, 0x40)                 # 000: JPL 040 (ST=1 after reset)
    a.b(0x68, 0x08)                 # 002: external interrupt -> 008
    a.pc = 0x08                     # handler: read the command, scramble, return
    a.b(0x80, 0x13, 0x12)           # LYI 0; IN; INK
    rnd_ins(a, r, 24)
    a.b(0x3c)                       # RTI
    subs = []
    a.pc = 0x30                     # three subroutines
    for _ in range(3):
        subs.append(a.pc)
        rnd_ins(a, r, 4)
        a.b(0x2c)
    a.pc = 0x40
    a.b(0x3e, 0x04)                 # EN 04: external interrupt only
    loop = a.pc
    jpa_pages = [0x0e, 0x0f]        # JPA targets live in the last pages
    pads = set()
    while a.pc < 0x360:
        kind = r.random()
        if kind < 0.55:
            rnd_ins(a, r, r.randrange(1, 6))
        elif kind < 0.75:           # conditional forward branch over a few instructions
            base, cnt = ENCN[r.choice(['TBIT', 'TBA', 'CI', 'CYI'])]
            a.b(base + r.randrange(cnt))
            at = a.pc; a.jpl()
            rnd_ins(a, r, r.randrange(1, 4))
            a.patch(at, a.pc)
        elif kind < 0.85:           # conditional call
            a.b(ENC1[r.choice(['TSTC', 'TSTZ', 'NOP', 'TSTI'])])
            a.call(r.choice(subs))
        elif kind < 0.92:           # conditional JMP inside the page
            a.b(ENC1[r.choice(['TSTC', 'TSTZ', 'TSTI'])])
            tgt = a.pc + 1 + r.randrange(1, 3)
            if (tgt >> 6) != ((a.pc + 1) >> 6):
                a.b(0x00); continue
            a.b(0xc0 | (tgt & 0x3f))
            rnd_ins(a, r, 2)
            a.pc = tgt
        else:                       # computed jump to a free landing pad
            free = [(p, n) for p in jpa_pages for n in range(16) if ((p << 6) | (n << 2)) not in pads]
            if not free:
                continue
            page, n = r.choice(free)
            a.b(0x90 + n, 0x3d, page)
            ret = a.pc
            pad = (page << 6) | (n << 2)
            pads.add(pad)
            a.pc = pad
            rnd_ins(a, r, 1)
            a.jpl(ret)
            a.pc = ret
    a.b(0x00)                       # ST=1
    a.jpl(loop)
    for at, tgt in a.fix:
        if tgt is not None:
            a.patch(at, tgt)
    open(out, 'wb').write(a.rom)

main()
