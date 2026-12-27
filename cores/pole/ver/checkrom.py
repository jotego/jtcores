#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the Pole Position ROM layout produced by jtframe mra and jtutil sdram.

Run it in cores/pole/ver/<setname> after `jtframe mra pole` and `jtutil sdram`.
It reads rom.bin, sdram_bank0-3.bin, cfg/macros.def and the MAME data in
$JTROOT/doc/mame.xml, and checks:

- every ROM file of the set against its MAME CRC, at the place mem.yaml reads
  it: 8-bit regions byte by byte, the alpha and view ROMs after gfx_sort hvvv,
  the Z8002 programs with the even byte on D15-8, the sprite regions as
  {planes 2-3, planes 0-1} words
- the Z8002 reset PC (word at byte 4) of sub1 and sub2
- the sub1 stick steering patch of cfg/mame2mra.toml, found once in the
  program, which is undone before the CRC check
- the PROMs and the four MCU ROMs in the PROM area of rom.bin

Usage: checkrom.py [setname]   (default: name of the current folder)
"""

import os
import re
import sys
import zlib

# Z8002 reset PC expected per set (plan section 2.5). Sets not listed only
# print the value
RESET_PC = {
    "polepos": (0x3300, 0x2800),
}

# PROM area layout, in the order of the PROM BRAMs in mem.yaml
PROM_REGIONS = [("proms", 0x1040), ("namco", 0x100)]
MCU_ROMS = [("51xx.bin", "c2f57ef8"), ("52xx.bin", "3257d11e"),
            ("53xx.bin", "b326fecb"), ("54xx.bin", "ee7357e0")]


def read_macros(path):
    macros = {}
    for line in open(path):
        line = line.split("#")[0].strip()
        m = re.match(r"(\w+)=(0x[0-9a-fA-F]+|\d+)$", line)
        if m:
            macros[m.group(1)] = int(m.group(2), 0)
    return macros


def read_machine(xml_path, setname):
    text = open(xml_path, encoding="utf-8").read()
    m = re.search(r'<machine name="%s" .*?</machine>' % re.escape(setname), text, re.S)
    if not m:
        sys.exit("%s not found in %s" % (setname, xml_path))
    roms = []
    for r in re.finditer(r"<rom ([^>]*)/>", m.group(0)):
        attr = dict(re.findall(r'(\w+)="([^"]*)"', r.group(1)))
        if attr.get("status") == "nodump":
            continue
        roms.append({"name": attr["name"], "size": int(attr["size"]), "crc": attr["crc"],
                     "region": attr["region"], "offset": int(attr["offset"], 16)})
    return roms


class Banks:
    def __init__(self):
        # jtutil sdram writes each 16-bit word with the high byte first
        # sprite ROMs live in BRAM now: jtutil sdram writes no bank 3
        self.data = [open(f, "rb").read() if os.path.exists(f) else None
                     for f in ("sdram_bank%d.bin" % k for k in range(4))]

        self.fix = {}   # (bank, word address) -> word read instead

    def word(self, bank, waddr):
        if (bank, waddr) in self.fix:
            return self.fix[(bank, waddr)]
        d = self.data[bank]
        return (d[2 * waddr] << 8) | d[2 * waddr + 1]

    def unpatch(self, bank, wbase, words):
        # undo the stick steering patch of cfg/mame2mra.toml: the jump to
        # 7F00 replaces ld r1,%825C; ld r0,r1 in the sub1 program
        patch, orig = [0x5e08, 0x7f00, 0xa765], [0x6101, 0x825c, 0xa110]
        found = 0
        for a in range(wbase, wbase + words - 2):
            if [self.word(bank, a + k) for k in range(3)] == patch:
                for k in range(3):
                    self.fix[(bank, a + k)] = orig[k]
                found += 1
        return found

    def byte(self, bank, baddr):
        w = self.word(bank, baddr >> 1)
        return (w >> 8) & 0xff if baddr & 1 else w & 0xff


def gfx4(a):
    return (a & ~0xf) | ((a & 7) << 1) | ((a >> 3) & 1)


def crc(data):
    return "%08x" % (zlib.crc32(bytes(data)) & 0xffffffff)


class Checker:
    def __init__(self):
        self.errors = 0
        self.checks = 0

    def expect(self, ok, msg):
        self.checks += 1
        if not ok:
            self.errors += 1
            print("ERROR: " + msg)


def main():
    setname = sys.argv[1] if len(sys.argv) > 1 else os.path.basename(os.getcwd())
    jtroot = os.environ.get("JTROOT")
    if not jtroot:
        sys.exit("JTROOT is not defined")
    macros = read_macros(os.path.join(jtroot, "cores", "pole", "cfg", "macros.def"))
    roms = read_machine(os.path.join(jtroot, "doc", "mame.xml"), setname)
    banks = Banks()
    rom = open("rom.bin", "rb").read()
    header = macros["JTFRAME_HEADER"]
    chk = Checker()

    ba = [0, macros["JTFRAME_BA1_START"], macros["JTFRAME_BA2_START"], macros["JTFRAME_BA3_START"]]
    # region name -> (bank, start in the .rom payload, kind)
    regions = {
        "maincpu":    (0, 0, "byte"),
        "sub1":       (0, macros["SUB1_START"], "z8002"),
        "sub2":       (0, macros["SUB2_START"], "z8002"),
        "engine":     (1, ba[1], "byte"),
        "52xx":       (1, macros["PCM_START"], "byte"),
        "chars":      (2, ba[2], "gfx4"),
        "tiles":      (2, macros["VIEW_START"], "gfx4"),
        "road":       (2, macros["ROAD_START"], "byte"),
        "sprites":    (3, ba[3], "planes"),
        "bigsprites": (3, macros["OBJBIG_START"], "planes"),
        "scalelut":   (3, macros["ZOOM_START"], "byte"),
    }
    half = {"sprites": 0x2000, "bigsprites": 0x8000}
    sub1_base = (macros["SUB1_START"] - ba[0]) >> 1
    chk.expect(banks.unpatch(0, sub1_base, 0x2000) == 1,
               "%s: sub1 stick steering patch not found once" % setname)

    for r in roms:
        reg = r["region"]
        if reg not in regions:
            continue
        bank, start, kind = regions[reg]
        if banks.data[bank] is None:
            continue
        base = start - ba[bank]
        n, off = r["size"], r["offset"]
        if kind == "byte":
            data = [banks.byte(bank, base + off + i) for i in range(n)]
        elif kind == "gfx4":
            # mem.yaml gfx_sort hvvv: byte address bits {h,v2,v1,v0} are
            # stored as {v2,v1,v0,h}, so a 16-bit word is one 8-pixel row
            data = [banks.byte(bank, base + gfx4(off + i)) for i in range(n)]
        elif kind == "z8002":
            # ROM_LOAD16_BYTE: even offset on D15-8. polepos2b cpu-4k.rom is
            # also copied on D7-0
            wbase = (base >> 1) + (off >> 1)
            sh = 8 if (off & 1) == 0 else 0
            data = [(banks.word(bank, wbase + i) >> sh) & 0xff for i in range(n)]
            if r["name"] == "cpu-4k.rom":
                low = [banks.word(bank, wbase + i) & 0xff for i in range(n)]
                chk.expect(low == data, "%s: cpu-4k.rom is not copied on D7-0" % setname)
        else:
            # planes 0-1 in the first half of the MAME region (D7-0),
            # planes 2-3 in the second half (D15-8)
            hi = off >= half[reg]
            wbase = (base >> 1) + (off % half[reg])
            sh = 8 if hi else 0
            data = [(banks.word(bank, wbase + i) >> sh) & 0xff for i in range(n)]
        got = crc(data)
        chk.expect(got == r["crc"], "%s %-10s %-14s CRC %s, expected %s" %
                   (setname, reg, r["name"], got, r["crc"]))

    # Z80 first byte
    z80 = [r for r in roms if r["region"] == "maincpu" and r["offset"] == 0][0]
    print("Z80 byte 0 = %02X (%s)" % (banks.byte(0, 0), z80["name"]))

    # Z8002 reset: FCW at byte 2, PC at byte 4
    pcs = []
    for reg in ("sub1", "sub2"):
        w = (macros[reg.upper() + "_START"] >> 1)
        fcw, pc = banks.word(0, w + 1), banks.word(0, w + 2)
        pcs.append(pc)
        print("%s reset FCW=%04X PC=%04X" % (reg, fcw, pc))
    if setname in RESET_PC:
        chk.expect(tuple(pcs) == RESET_PC[setname], "%s: reset PC %04X/%04X, expected %04X/%04X" %
                   ((setname,) + tuple(pcs) + RESET_PC[setname]))

    # PROM area: MAME proms and namco regions, then the MCU ROMs
    pos = header + macros["JTFRAME_PROM_START"]
    for reg, size in PROM_REGIONS:
        for r in [r for r in roms if r["region"] == reg]:
            got = crc(rom[pos + r["offset"]:pos + r["offset"] + r["size"]])
            chk.expect(got == r["crc"], "%s %-6s %-14s CRC %s, expected %s" %
                       (setname, reg, r["name"], got, r["crc"]))
        pos += size
    for name, expected in MCU_ROMS:
        got = crc(rom[pos:pos + 0x400])
        chk.expect(got == expected, "%s %s CRC %s, expected %s" % (setname, name, got, expected))
        pos += 0x400
    chk.expect(pos == len(rom), "%s: rom.bin is 0x%X bytes, expected 0x%X" % (setname, len(rom), pos))

    print("%s: %d checks, %d errors" % (setname, chk.checks, chk.errors))
    sys.exit(1 if chk.errors else 0)


if __name__ == "__main__":
    main()
