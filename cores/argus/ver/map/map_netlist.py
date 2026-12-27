import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from video_gates import VideoGates, d6, d8, q6, q8

timing = sys.argv[2:] == ["--timing"]
gates = VideoGates(sys.argv[1], timing)
net, source, read = gates.net, gates.source, gates.read
bus, outputs, latch = gates.bus, gates.outputs, gates.latch
parts, body = gates.parts, gates.body

gates.require_parts({
    "74LS273": (8, 9, 11, 12, 33, 36, 37, 55, 56, 57, 58, 62), "74LS174": (21, 48, 49, 50),
    "74LS283": (23, 24, 25, 39, 40, 41, 54, 53), "74LS86": (5, 15, 17, 20, 22, 47, 63, 153, 154),
    "74LS138": (67,), "74LS08": (106, 139), "74LS04": (52, 137), "7408": (105,), "74LS32": (83, 122, 155),
    "74LS157": (34, 126), "74LS374": (69,), "74LS74A": (51, 70),
})

assert net(128, 9) == net(105, 12) == net(122, 10)
assert net(105, 13) == "+5V" and net(105, 11) == net(48, 9)
assert net(83, 1) == net(83, 5) == net(83, 12) == "GND"
assert net(83, 2) == net(83, 4) == net(83, 13)
assert all(net(chip, pin) == net(83, 3) for chip in (47, 63) for pin in (2, 5, 10, 13))
assert net(83, 6) == net(20, 2) == net(20, 4) == net(20, 13)
assert net(20, 6) == net(52, 1) != net(52, 2) == net(33, 11)
assert net(5, 14) == "+5V" and net(5, 12) == net(52, 12)
assert net(5, 12) not in (net(5, 14), net(51, 6))
assert net(52, 13) != net(52, 12)
assert net(25, 2) != net(25, 8) == "GND"
assert net(147, 11) == net(137, 9)
assert net(25, 2) == net(139, 11)
assert net(25, 6) == net(156, 6) == net(137, 8) == net(137, 11) == net(139, 12)
assert net(137, 10) == net(139, 10) and net(154, 11) == net(139, 9)
assert net(139, 13) == net(154, 3) == net(40, 15) == net(157, 15)
assert net(139, 8) == net(155, 13) and net(139, 11) == net(155, 12)
assert net(155, 11) == net(40, 11)
assert net(40, 11) == net(157, 11) != net(154, 11)
assert net(67, 4) == net(67, 5) == "GND"
assert net(67, 6) == net(48, 1) == "+5V"
assert net(67, 11) == net(106, 12)
assert net(106, 3) == net(48, 13)

for pin, low, high in ((11, 14, 13), (12, 8, 3), (13, 13, 14), (15, 3, 6), (18, 17, 11), (19, 7, 4)):
    assert net("ROM15", pin) == net(9, low) == net(21, high)
assert net(9, 11) == net(48, 12)
assert net(11, 11) == net(12, 11) == net(48, 9) != net(48, 12)
assert net(33, 11) != net(48, 7)
assert net("ROM15", 10) != net(48, 12)
assert net("ROM11", 10) != net(48, 2)
column_pins = (7, 6, 5, 4, 3, 25, 24, 21, 23, 2, 26, 27)
for pin, address in zip((5, 2, 19, 16), column_pins[:4], strict=True):
    assert net(11, pin) == net("ROM15", address)
for pin, address in zip((6, 9, 12, 15, 2, 5, 16, 19), column_pins[4:], strict=True):
    assert net(12, pin) == net("ROM15", address)
assert net(24, 7) == "GND"
for low, high in ((24, 40), (40, 25), (25, 41)):
    assert net(low, 9) == net(high, 7)
for chip, pin in ((25, 15), (25, 11), (41, 6), (41, 2), (41, 15), (41, 11)):
    assert net(chip, pin) == net(25, 2)
for reg, select in ((57, 4), (58, 5)):
    assert net(reg, 11) == net(35, select)
    for pin in d8:
        assert net(reg, pin) == net(56, pin)
assert net(9, 4) == net("ROM15", 17)
assert net(9, 18) == net("ROM15", 16)
for q, d in zip(q8, d8, strict=True):
    assert net(9, q) == net(8, d)
desc_pins = (6, 5, 4, 3, 25, 24, 21, 23)
for q, address in zip((15, 9, 12, 2, 19, 5, 16, 6), desc_pins, strict=True):
    assert net(8, q) == net("ROM11", address)
assert net(8, 11) == net(21, 9) == net(48, 2)
assert net(8, 6) != net("ROM11", 3)
assert net(70, 5) == net(22, 2) != net(22, 1) == net(39, 9)
assert net(37, 4) != net(50, 3)
assert net(37, 17) != net(50, 13)
assert net(37, 9) != net(36, 14)
assert net(36, 4) != net("ROM11", 16)
assert net(49, 9) == net(48, 10)
assert net(49, 9) not in (net(33, 11), net(48, 7))
assert net(48, 14) not in (net(106, 1), net(106, 2))
assert net(37, 19) not in (net(36, 3), net(36, 4))
assert net(37, 3) == net(50, 13)
assert net(37, 17) == net(50, 3)
assert net(37, 4) == net(50, 14) == net("ROM11", 18)
assert net(37, 14) == net(50, 4) == net("ROM11", 19)
for q, d in zip(q8, d8):
    assert net(37, q) == net(36, d)
code_pins = (6, 12, 9, 19, 2, 16, 5, 15)
pattern_pins = (3, 25, 24, 21, 23, 2, 26, 27)
for q, pin in zip(code_pins, pattern_pins, strict=True):
    assert net(36, q) == net("ROM12", pin)
assert net(70, 2) == net(71, 12) == net(56, 13)
for q, pin in ((5, 23), (6, 27), (9, 3), (15, 24), (19, 26), (2, 21)):
    assert net(36, q) != net("ROM12", pin)
assert net(5, 2) == net(50, 12) != net(20, 2) == net(20, 4)
assert net(5, 3) == net(5, 5) == net(5, 10) == net(49, 13) == net(52, 13)
assert net(20, 10) == net(20, 5) == net(11, 6)
assert net(5, 1) == net(51, 5) != net(11, 15)
assert net(5, 13) == net(11, 15)
assert net(5, 12) not in (net(5, 3), net(5, 2), net(5, 1), net(20, 2))
assert net(51, 2) == net(21, 10) != net(21, 7)
assert net(51, 3) == net(51, 11) == net(48, 5) == net(50, 9) == net(36, 11)
assert net(21, 6) != net(21, 11)
assert net(5, 11) == net("ROM17", 4)
assert net(5, 6) == net("ROM17", 9)
assert net(5, 8) == net("ROM17", 10)
for pin in (3, 6, 11):
    assert net(20, pin) not in (net(5, 6), net(5, 8), net(5, 11))
assert net(5, 4) == net(11, 12)
assert net(5, 9) == net(11, 9)
assert net("ROM12", 4) not in (net(5, 3), net(5, 6))
for rom in ("ROM13", "ROM16", "ROM17"):
    assert net(rom, 4) == net("ROM12", 4)
assert net(35, 15) == "GND"
for pin, rom in enumerate(("ROM16", "ROM12", "ROM17", "ROM13")):
    assert net(35, 12-pin) == net(rom, 20)
assert net(21, 12) == net("ROM11", 2)
assert net(21, 2) == net("ROM11", 26)
assert net(21, 15) == net("ROM11", 27)
assert net(37, 8) == net("ROM11", 13)
assert net(37, 13) == net("ROM11", 12)
assert net(37, 9) == net(49, 3) != net(49, 4)
assert net(50, 3) == net("ROM11", 17)
assert net(50, 13) == net("ROM11", 16)
assert net(96, 13) == net(80, 3)
assert net(96, 12) == net(80, 2)
assert net(21, 1).startswith("unconnected-") or net(21, 1) == "+5V"

for i, p in enumerate((15, 5, 2, 16, 19, 12, 6, 9)):
    source(net(62, p), f"ly[{i}]")
for i in range(8):
    source(f"/BD{i}", f"scroll_data[{i}]")
for i, p in enumerate((11, 12, 13, 15, 16, 17, 18, 19)):
    for rom in ("ROM13", "ROM16", "ROM17"):
        assert net(rom, p) == net("ROM12", p)
    source(net("ROM12", p), f"gfx_data[{i}]")
for i, p in enumerate((11, 12, 13, 15, 16, 17, 18, 19)):
    source(net("ROM15", p), f"index_byte[{i}]")
for i, p in enumerate((11, 12, 13, 15, 16, 17, 18, 19)):
    source(net("ROM11", p), f"tile_data[{i}]")

for chip, pin, signal in (
    (35, 4, "x_low_we"), (35, 5, "x_high_we"), (48, 9, "x_cen"),
    (35, 6, "map_we"), (35, 7, "map_high_we"), (87, 13, "ram_we"), (48, 2, "index_cen"), (48, 12, "low_cen"),
    (48, 5, "code_cen"), (48, 10, "attr_cen"), (33, 11, "byte_cen"),
    (122, 8, "pxl_cen"), (48, 15, "color_cen"),
):
    driver = f"(clk && {signal})"
    if chip == 48 and pin in q6:
        driver = f"(stream ? phase_q[{q6.index(pin)}] : {driver})"
    if chip == 33:
        body.append(f"assign phase_pair = {read(52, 1)};")
        body.append("assign ic52_q = ~phase_pair;")
        if timing:
            driver = "pair_clock"
    source(net(chip, pin), driver)
for chip, pin, signal in (
    (83, 3, "(stream ? reverse_scan : invert_y)"),
    (83, 6, "reverse_scan"), (83, 11, "reverse_scan"),
):
    source(net(chip, pin), signal)

half_reverse = f"(stream ? {read(52, 13)} : !half_xor)"
if timing:
    body.append(f"assign tile_flip = {read(5, 2)};")
    half_reverse = f"(tile_only ? tile_flip : {read(52, 13)})"

for i, (counter, pin, gate, a, b, y) in enumerate((
    (128, 5, 153, 9, 10, 8), (148, 14, 153, 1, 2, 3),
    (148, 13, 153, 12, 13, 11), (148, 12, 153, 4, 5, 6),
    (148, 11, 154, 9, 10, 8), (147, 14, 154, 4, 5, 6),
    (147, 13, 154, 1, 2, 3), (147, 12, 154, 12, 13, 11),
)):
    assert net(counter, pin) == net(gate, a)
    assert net(83, 11) == net(gate, b)
    if i < 7:
        assert net(gate, y) == net(24 if i < 4 else 40, (6, 2, 15, 11, 5, 2, 15)[i])
        assert net(gate, y) == net(142 if i < 4 else 157, (6, 2, 15, 11, 6, 2, 15)[i])
    source(net(counter, pin), f"(stream ? raster_x[{i}] : (scan_x[{i}] ^ reverse_scan))")
source(net(147, 11), "(stream ? raster_x[8] : ~scan_x[8])")
for chip, pin, signal in (
    (52, 12, "~" + half_reverse),
    (137, 8, "~" + read(137, 9)),
    (137, 10, "~" + read(137, 11)),
    (139, 8, f"{read(139, 9)} & {read(139, 10)}"),
    (139, 11, f"{read(139, 12)} & {read(139, 13)}"),
    (155, 11, f"{read(155, 12)} | {read(155, 13)}"),
):
    name = f"scan_{chip}_{pin}"
    source(net(chip, pin), name)
    delay = "#10 " if timing else ""
    body.append(f"wire {delay}{name} = {signal};")

for chip in (55, 56, 57, 58, 11, 12, 33, 37, 36, 9, 8):
    latch(chip, range(8))
latch(21, range(6), check_clear=False)
latch(50, (0, 1, 4, 5))
latch(49, (0, 1, 2, 4, 5))
for chip, clear, preset, d, cp, q in (
    (51, 1, 4, 2, 3, 5), (51, 13, 10, 12, 11, 9), (70, 1, 4, 2, 3, 5)
):
    assert net(chip, clear) == net(chip, preset) == "+5V"
    name = f"ic{chip}_q{q}"
    source(net(chip, q), name)
    delay = "#20 " if timing else ""
    body.append(f"reg {name}; always @(posedge {read(chip, cp)}) {name} <= {delay}{read(chip, d)};")

for chip in (47, 63, 22, 15, 17, 20, 5, 153, 154):
    for a, b, y in ((1, 2, 3), (4, 5, 6), (9, 10, 8), (12, 13, 11)):
        if chip == 15 and y != 3:
            continue
        name = f"xor_{chip}_{y}"
        source(net(chip, y), name)
        delay = "#10 " if timing else ""
        polarity = read(chip, b)
        if (chip, b) == (63, 10):
            polarity = f"(stream ? {polarity} : invert_msb)"
        body.append(f"wire {delay}{name} = {read(chip, a)} ^ {polarity};")

for origin, dest in (
    ((20, 3), ("ROM15", 10)), ((20, 3), ("ROM11", 10)),
    ((20, 6), (67, 1)), ((20, 3), (67, 2)), ((20, 11), (67, 3)),
    ((67, 13), (48, 3)), ((67, 9), (48, 4)), ((67, 11), (48, 6)), ((67, 15), (48, 11)),
    ((67, 13), (106, 1)), ((67, 15), (106, 2)), ((67, 9), (106, 13)), ((106, 11), (48, 14)),
):
    assert net(*origin) == net(*dest), (origin, dest)

decoder = outputs(67, (15, 14, 13, 12, 11, 10, 9, 7))
body.extend((
    f"jt74138 u67(.e1_b(1'b0), .e2_b(1'b0), .e3(1'b1), .a({bus(67, (1, 2, 3))}), "
    f".y_b({decoder}), .VDD(1'b1), .VSS(1'b0));",
    f"assign phase_d = {bus(48, d6)};",
    f"jt74174 u48(.clk({read(48, 9)}), .d(phase_d), .q(phase_q), .cl_b(stream), .VDD(1'b1), .VSS(1'b0));",
    f"assign phase_index = {read('ROM15', 10)};",
    f"assign phase_tile = {read('ROM11', 10)};",
    f"assign ref_reverse = {read(5, 3)};",
))
for a, b, y in ((1, 2, 3), (12, 13, 11)):
    name = f"and_106_{y}"
    source(net(106, y), name)
    body.append(f"wire #10 {name} = {read(106, a)} & {read(106, b)};")

for chip in (23, 24, 25, 39, 40, 41, 54, 53):
    q = outputs(chip, (4, 1, 13, 10, 9))
    b = bus(chip, (6, 2, 15, 11))
    if chip == 40:
        b = "{(stream ? " + read(40, 11) + " : scan_x[7]), " + bus(40, (6, 2, 15)) + "}"
    body.append(
        f"jt74283 u{chip}(.a({bus(chip, (5, 3, 14, 12))}), .b({b}), "
        f".cin({read(chip, 7)}), .s({q}[3:0]), .cout({q}[4]), .VDD(1'b1), .VSS(1'b0));"
    )

for chip in (34, 126):
    assert net(chip, 15) == "GND"
    q = outputs(chip, (4, 7, 9, 12))
    a = bus(34, (2, 5, 11, 14)) if chip == 34 else "4'b0"
    b = bus(34, (3, 6, 10, 13)) if chip == 34 else "{" + bus(126, (10, 13)) + ", 1'b0, " + read(126, 3) + "}"
    sel = read(34, 1) if chip == 34 else "1'b1"
    body.append(f"jt74157 u{chip}(.S({sel}), .Gn(1'b0), .A({a}), .B({b}), .Y({q}), .VDD(1'b1), .VSS(1'b0));")

for i, p in enumerate(q8):
    source(net(69, p), f"pa[{i}]")
body.append(f"reg [7:0] pa; always @(posedge {read(69, 11)}) pa <= {bus(69, d8)};")

for name, chip, pins in (
    ("index_word", "ROM15", (9, 8) + column_pins),
    ("desc_word", "ROM11", (9, 8, 7) + desc_pins + (2, 26, 27)),
    ("pattern_addr", "ROM12", (10, 9, 8, 7, 6, 5, 4) + pattern_pins),
    ("map_group", "ROM15", (9, 8)), ("desc_hi", "ROM11", (2, 26, 27)),
    ("desc_lo", "ROM11", desc_pins),
    ("low_d3", 9, (2,)), ("low_d6", 9, (16,)), ("high_d3", 21, (7,)),
    ("gfx_bank", 35, (14, 13)), ("tile_code", 36, code_pins),
    ("gfx_a14_a7", "ROM12", pattern_pins),
    ("desc_row", "ROM11", (9, 8, 7)), ("ram_row", 127, (7, 6, 5)),
    ("gfx_y", "ROM12", (8, 7, 6, 5)), ("gfx_x", "ROM12", (10, 9, 4)),
    ("pal_addr", 80, (8, 7, 6, 5, 4, 3, 2, 1)),
):
    if chip == "ROM12":
        for rom in ("ROM13", "ROM16", "ROM17"):
            assert all(net(rom, p) == net(chip, p) for p in pins)
    body.append(f"assign ref_{name} = {bus(chip, pins)};")

gates.emit()
