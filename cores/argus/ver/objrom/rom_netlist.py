import sys
import xml.etree.ElementTree as ET
from pathlib import Path

xml = ET.parse(sys.argv[1])
nets = {
    (p.get("ref"), int(p.get("pin"))): n.get("code")
    for n in xml.findall("nets/net") for p in n.findall("node") if p.get("pin").isdigit()
}
types = {p.get("ref"): p.findtext("value") for p in xml.findall("components/comp")}


def net(chip, pin):
    return nets[f"IC{chip}" if isinstance(chip, int) else chip, pin]


def common(*pins):
    if len({net(*p) for p in pins}) != 1:
        raise ValueError(f"Check schematic path {pins}")


def drive(lines, chip, pin, value):
    k = net(chip, pin)
    if k in lines:
        raise ValueError(f"IC{chip}.{pin} conflicts with {lines[k]}")
    lines[k] = value


def read(lines, chip, pins):
    return sum(lines[net(chip, pin)] << i for i, pin in enumerate(pins))


def latch(lines, chip):
    for d, q in zip((3, 4, 7, 8, 13, 14, 17, 18), (2, 5, 6, 9, 12, 15, 16, 19)):
        drive(lines, chip, q, lines[net(chip, d)])


def table(filename, count, fn):
    with Path(filename).open("w") as out:
        for i in range(count):
            print(format(fn(i), "x"), file=out)


banks = ((5, 6, 15, 30), (31, 42, 43, 55))
roms = (109, 100, 87, 74)
a = (10, 9, 8, 7, 6, 5, 4, 3, 25, 24, 21, 23, 2, 26, 27)
d = (11, 12, 13, 15, 16, 17, 18, 19)
for device, chips in {
    "27256": roms, "74161": (60, 48, 84), "74LS86": (61, 62), "74LS157": (64, 92, 105),
    "74LS174": (54, 65, 66), "74LS273": (75, 76, 77, 63, 68, 79), "74LS139": (108,),
    "74LS175": (88, 99), "74LS74": (113,), "74LS138": (86,), "HM6264P-15": sum(banks, ()),
    "74LS163A": (28, 39, 40), "74x161 / 163 ?": (90, 91),
    "74LS04": (47, 53), "74LS30": (49,), "7400": (51,), "74LS08": (52,),
    "74LS32": (106,), "74161N": (97,),
    "7425": (50,), "74LS245": (73, 67, 78), "HY2116-10": (71,), "74LS20": (58,),
}.items():
    for chip in chips:
        if types[f"IC{chip}"] != device:
            raise ValueError(f"Check IC{chip} type")
for pin in a + d + (20,):
    common(*((chip, pin) for chip in roms))
common((108, 15), (108, 8), (64, 15), (64, 8), (73, 1), (73, 19))
common((75, 1), (75, 20), (63, 1), (63, 20), (65, 1), (66, 1))
common((63, 11), (50, 9), (47, 6))
common((66, 12), (53, 1))
common((49, 1), (50, 1), (48, 14))
common((49, 2), (60, 13), (62, 5))
common((49, 12), (48, 13), (50, 2))
common((50, 8), (91, 7), (91, 10), (51, 9), (53, 13))
common((50, 6), (51, 10))
common((50, 3), (50, 11), (50, 14), (51, 14))
common((51, 8), (90, 9), (91, 9))
common((53, 12), (28, 9), (39, 9), (40, 9))
common((91, 15), (90, 7), (90, 10))
common((49, 11), (47, 4))
common((51, 1), (52, 1), (51, 14))
common((106, 12), (52, 6))
common((39, 7), (39, 10), (28, 15))
common((39, 3), (53, 2))
common((27, 1), (40, 14))
common((47, 3), (60, 11))
common((49, 6), (60, 14))
common((49, 8), (51, 2))
common((51, 3), (52, 4))
common((53, 10), (52, 5))
common((58, 8), (84, 7), (84, 10), (53, 11))
common((84, 11), (47, 9))
common((47, 8), (58, 13))
for out, pin in zip((14, 13, 12), (12, 10, 9)):
    common((84, out), (58, pin))
common((106, 13), (84, 15))
common((106, 11), (97, 7), (97, 10), (85, 13))
common((39, 14), (51, 12))
common((51, 11), (53, 3))
common((53, 4), (27, 5), (27, 10))
common((53, 5), (88, 3), (106, 2), (106, 4))
if net(53, 4) == net(53, 5):
    raise ValueError("Check isolation between IC53 pins 4 and 5")
common((19, 5), (19, 10), (27, 12))
for pin in range(2, 10):
    common(("SIP1", pin), (78, pin))
    common(("SIP2", pin), (67, pin))
common((60, 2), (48, 2), (52, 3))
common((73, 20), (60, 16), *((60, pin) for pin in (3, 4, 5, 6, 7, 9, 10)))
common((83, 16), (83, 1), (83, 4), (83, 6), (73, 20))
common((83, 8), (83, 3), (83, 5), (73, 10))
if net(73, 20) == net(73, 10):
    raise ValueError("Check isolation between the +5 V and ground rails at IC73")
common((60, 14), (47, 5), (62, 12))
common((66, 2), (65, 3))
common((66, 5), (65, 4))
common((65, 2), (62, 2), (62, 4), (61, 10), (54, 4))
common((65, 5), (62, 10), (61, 2), (61, 5), (61, 13))
common((54, 5), (62, 13))
common((54, 9), (113, 6))
common((99, 9), (98, 3), (84, 2), (113, 3))
common((99, 16), (99, 1), (113, 1), (113, 4), (54, 1), (75, 20), (76, 1), (77, 1), (68, 1), (79, 1))
common((86, 4), (86, 5), (86, 8), (67, 1), (78, 1), (105, 15), (92, 15))
common((86, 6), (107, 2), (114, 8), (89, 4))
common((86, 7), (113, 2))
common((54, 3), (66, 13))
common((54, 11), (66, 14))
common((54, 6), (66, 15))
common((54, 7), (51, 13))
common((68, 11), (79, 11), (40, 14))
common((105, 1), (92, 1), (85, 2))
for y, data_pin in ((12, 4), (11, 5), (10, 12), (9, 13)):
    common((86, y), (99, data_pin))
common((99, 3), (77, 11))
common((99, 6), (76, 11))
common((99, 11), (66, 9))
common((99, 14), (65, 9), (75, 11))
common((74, 20), (74, 14))
common((60, 15), (48, 7), (48, 10))
common((62, 11), (64, 1))
for pin, out in zip((5, 1, 2, 4), (12, 4, 7, 9)):
    common((58, pin), (64, out))
distinct = {}
for chip, pins in (
    (74, a + d + (14, 28)), (71, (9, 10, 11, 13, 14, 15, 16, 17)),
    (73, range(2, 10)), (60, range(11, 15)), (48, range(11, 15)),
    (99, (3, 6, 11, 14)), (113, (6,)), (62, (2, 10, 11, 13)), (65, (7, 10)), (66, (7, 10)),
    (63, (2, 5, 6, 9, 11, 12, 15, 16, 19)), (64, (4, 7, 9, 12)),
):
    for pin in pins:
        drive(distinct, chip, pin, f"IC{chip}.{pin}")
for chip in roms:
    drive(distinct, chip, 22, f"IC{chip}.22")


def list_byte(value):
    lines = {}
    for i, pin in enumerate((9, 10, 11, 13, 14, 15, 16, 17)):
        drive(lines, 71, pin, (value >> i) & 1)
    for pin in range(2, 10):
        drive(lines, 73, pin, lines[net(73, 20 - pin)])
    return lines


def pattern(code):
    low = list_byte(code)
    latch(low, 75)
    upper = list_byte((code >> 8) << 6)
    for chip in (66, 65):
        for inp, out in ((6, 7), (11, 10)):
            drive(upper, chip, out, upper[net(chip, inp)])
    bank = read(upper, 108, (14, 13))
    enable = net(108, 12 - bank)
    chip, = (c for c in roms if net(c, 22) == enable)
    return (roms.index(chip) << 8) | read(low, chip, a[7:])


def offset(index):
    lines = {}
    for i in range(8):
        drive(lines, 60 if i < 4 else 48, 14 - (i % 4), (index >> i) & 1)
    for i, (chip, pin) in enumerate(((54, 5), (65, 2), (65, 5))):
        drive(lines, chip, pin, (index >> (8 + i)) & 1)
    for chip in (61, 62):
        for p, q, out in ((1, 2, 3), (4, 5, 6), (9, 10, 8), (12, 13, 11)):
            drive(lines, chip, out, lines[net(chip, p)] ^ lines[net(chip, q)])
    return (read(lines, 74, a[:7]) << 1) | lines[net(64, 1)]


def mux(lines, chip, select):
    for p, q, out in ((2, 3, 4), (5, 6, 7), (11, 10, 9), (14, 13, 12)):
        drive(lines, chip, out, lines[net(chip, q if select else p)])


def pixel(index):
    lines = {}
    for bit, pin in enumerate(d):
        drive(lines, 74, pin, (index >> bit) & 1)
    latch(lines, 63)
    mux(lines, 64, index & 256)
    return read(lines, 58, (5, 1, 2, 4))


def capture(slot, enabled):
    lines = {}
    for i, pin in enumerate((14, 13, 12, 11)):
        drive(lines, 84, pin, (slot >> i) & 1)
    if read(lines, 71, (8, 7, 6)) != slot % 8:
        raise ValueError(f"IC71 slot address {slot}")
    drive(lines, 114, 8, int(enabled))
    drive(lines, 86, 8, 0)
    active = read(lines, 86, (4, 5, 6)) == 4
    address = read(lines, 86, (1, 2, 3))
    for i, pin in enumerate((15, 14, 13, 12, 11, 10, 9, 7)):
        drive(lines, 86, pin, int(not active or i != address))
    for inp, out in ((4, 3), (5, 6), (12, 11), (13, 14)):
        drive(lines, 99, out, 1 - lines[net(99, inp)])
    drive(lines, 113, 6, 1 - lines[net(113, 2)])
    clocks = ((77, 11), (76, 11), (66, 9), (75, 11), (54, 9))
    for phase, pin in enumerate(clocks, 3):
        if lines[net(*pin)] != (enabled and phase == slot % 8):
            raise ValueError(f"Check capture {pin} at slot {slot}, enable {enabled}")


def position(value):
    lines = list_byte(value)
    for reg, lo, hi in ((77, 91, 90), (76, 40, 28)):
        latch(lines, reg)
        count = read(lines, lo, range(3, 7)) | (read(lines, hi, range(3, 7)) << 4)
        if count != value:
            raise ValueError(f"IC{reg} position {count:02x} for {value:02x}")


def controls(value):
    lines = list_byte(value)
    for chip, pairs in ((66, ((3, 2), (4, 5), (13, 12), (14, 15))), (65, ((3, 2), (4, 5))), (54, ((4, 5), (6, 7)))):
        for inp, out in pairs:
            drive(lines, chip, out, lines[net(chip, inp)])
    drive(lines, 53, 2, 1 - read(lines, 53, (1,)))
    if read(lines, 39, (3,)) != 1 - (value & 1):
        raise ValueError(f"Check X bit 8 for attribute {value:02x}")
    x_rev, y_rev = (value >> 4) & 1, (value >> 5) & 1
    if read(lines, 62, (2, 10, 13)) != (x_rev | (y_rev << 1) | (x_rev << 2)):
        raise ValueError(f"Check X/Y reversal and nibble swap for {value:02x}")
    if read(lines, 51, (13,)) != (value >> 1) & 1:
        raise ValueError(f"Check delayed LD1 for {value:02x}")
    for x8 in range(2):
        stage = lines.copy()
        drive(stage, 39, 14, x8)
        drive(stage, 51, 11, int(read(stage, 51, (12, 13)) != 3))
        drive(stage, 53, 4, 1 - read(stage, 53, (3,)))
        if read(stage, 27, (5, 10)) != (3 if x8 and value & 2 else 0):
            raise ValueError(f"Check DOT_GATE for X8={x8} and attribute {value:02x}")


def image_byte(value, pen):
    data = list_byte(value)
    for inp, out in ((3, 2), (11, 10), (13, 12), (14, 15)):
        drive(data, 54, out, data[net(54, inp)])
    for i, pin in enumerate((12, 4, 7, 9)):
        drive(data, 64, pin, (pen >> i) & 1)
    return data


def image_pair(value, pen):
    lines = {}
    expected = ((value & 15) << 4) | pen
    for side, (driver, reg) in enumerate(((67, 68), (78, 79))):
        data = image_byte(value ^ (255 * side), pen ^ (15 * side))
        for pin in range(2, 10):
            drive(lines, driver, pin, data[net(driver, 20 - pin)])
        for chip in banks[side]:
            if read(lines, chip, d) != expected ^ (255 * side):
                raise ValueError(f"Check IC{chip} object data {value:02x}/{pen:x}")
        latch(lines, reg)
    for side in range(2):
        rail = lines.copy()
        for chip in (105, 92):
            mux(rail, chip, side)
        if read(rail, "J2", range(24, 40, 2)) != expected ^ (255 * side):
            raise ValueError(f"Check VL bank {side} data {value:02x}/{pen:x}")


def check_row_control(lines, count, byte_clk):
    drive(lines, 47, 6, byte_clk)
    for strobe, inputs, out in ((3, (1, 2, 4, 5), 6), (11, (9, 10, 12, 13), 8)):
        drive(lines, 50, out, int(read(lines, 50, (strobe,)) and not read(lines, 50, inputs)))
    drive(lines, 53, 12, 1 - read(lines, 53, (13,)))
    drive(lines, 51, 8, int(read(lines, 51, (9, 10)) != 3))
    row = not byte_clk and (count & 14) == 0
    if read(lines, 91, (7, 10)) != 3 * row:
        raise ValueError(f"Check IC91 enables at {count:02x}/{byte_clk}")
    if any(read(lines, chip, (9,)) != int(not row) for chip in (28, 39, 40)):
        raise ValueError(f"Check X preload at {count:02x}/{byte_clk}")
    if any(read(lines, chip, (9,)) != int(not (row and count < 16)) for chip in (90, 91)):
        raise ValueError(f"Check Y preload at {count:02x}/{byte_clk}")
    return read(lines, 63, (11,)), not read(lines, 40, (9,)), not read(lines, 91, (9,))


def check_dot_decode():
    captures, reload_x, reload_y = [], [], []
    previous = 0
    for count in range(256):
        lines = {}
        for bit in range(8):
            drive(lines, 60 if bit < 4 else 48, 14 - bit % 4, (count >> bit) & 1)
        drive(lines, 47, 4, 1 - read(lines, 47, (3,)))
        match = read(lines, 49, (1, 2, 3, 4, 5, 6, 11, 12)) == 255
        drive(lines, 49, 8, int(not match))
        drive(lines, 51, 14, 1)
        byte_clk = 1 - read(lines, 47, (5,))
        clock, x, y = check_row_control(lines.copy(), count, byte_clk)
        if clock and not previous:
            captures.append(count)
        previous = clock
        if x:
            reload_x.append(count)
        if y:
            reload_y.append(count)
        drive(lines, 51, 3, int(read(lines, 51, (1, 2)) != 3))
        for oc in range(16):
            stage = lines.copy()
            for bit in range(4):
                drive(stage, 84, 14 - bit, (oc >> bit) & 1)
            drive(stage, 47, 8, 1 - read(stage, 47, (9,)))
            drive(stage, 58, 8, int(read(stage, 58, (9, 10, 12, 13)) != 15))
            drive(stage, 53, 10, 1 - read(stage, 53, (11,)))
            drive(stage, 52, 6, int(read(stage, 52, (4, 5)) == 3))
            carry = read(stage, 84, (10, 11, 12, 13, 14)) == 31
            drive(stage, 84, 15, int(carry))
            drive(stage, 106, 11, int(bool(read(stage, 106, (12, 13)))))
            step = read(stage, 97, (7, 10)) == 3
            if step != (oc == 15 or (count == 0xf7 and oc == 7)):
                raise ValueError(f"Check list step at DC={count:02x} OC={oc:x}")
    if captures != list(range(0, 256, 2)) or reload_x != list(range(1, 256, 16)) or reload_y != [1]:
        raise ValueError("Check byte clock and X/Y preload phase over one counter cycle")


check_dot_decode()
print("PASS 4096 list states: carry at OC=F, extra step only at DC=F7 and OC=7")
print("PASS IC47 and IC50: 128 rising IC63 clocks, 16 X reload requests and one Y preload per DC cycle")
for slot in range(16):
    for enabled in (False, True):
        capture(slot, enabled)
for value in range(256):
    position(value)
    controls(value)
    for pen in range(16):
        image_pair(value, pen)
print("PASS IC51D and IC53B qualify both write branches for 512 X8/attribute combinations")
print("PASS Argus 32 capture states, 256 X/Y preloads and control bytes, 4096 object pairs on both SRAM buses to J2")

table("high.hex", 1024, pattern)
table("low.hex", 2048, offset)
table("color.hex", 512, pixel)
