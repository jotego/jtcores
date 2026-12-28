import sys
import xml.etree.ElementTree as ET


netlist = ET.parse(sys.argv[1])
nets = {
    node.get("ref").removeprefix("V-") + "." + node.get("pin"): net.get("name")
    for net in netlist.findall("nets/net")
    for node in net.findall("node")
}
types = {
    part.get("ref").removeprefix("V-"): part.findtext("value")
    for part in netlist.findall("components/comp")
}
symbols = {"+5V": "1'b1", "GND": "1'b0", nets["IC128.11"]: "osc"}


def signal(chip, pin):
    net = nets[f"{chip}.{pin}"]
    if net.startswith("unconnected-"):
        raise ValueError(f"{chip}.{pin} has no connection")
    if net not in symbols:
        symbols[net] = f"n_{chip}_{pin}"
    return symbols[net]


def bus(chip, pins):
    return "{" + ", ".join(signal(chip, pin) for pin in pins) + "}"


def instance(kind, label, ports):
    wiring = ", ".join(f".{name}({net})" for name, net in ports.items())
    return f"{kind} {label}({wiring});"


def counter(chip):
    assert types[chip] == "74LS161A" and signal(chip, 1) == "1'b1"
    return instance("jt74163", chip, {
        "cet": signal(chip, 10), "cep": signal(chip, 7), "ld_b": signal(chip, 9),
        "clk": signal(chip, 2), "cl_b": signal(chip, 1),
        "d": bus(chip, (6, 5, 4, 3)), "q": bus(chip, (11, 12, 13, 14)),
        "ca": signal(chip, 15),
    })


def flip_flop(chip, half):
    assert types[chip] == "74LS74A"
    clr, data, clk, pre, q, q_n = (1, 2, 3, 4, 5, 6) if half == "a" else (13, 12, 11, 10, 9, 8)
    assert signal(chip, pre) == "1'b1"

    def output(pin):
        net = nets[f"{chip}.{pin}"]
        if net.startswith("unconnected-"):
            return symbols.get(net, "")
        return signal(chip, pin)

    return instance("argus_reference_ff", chip + half, {
        "clk": signal(chip, clk), "data": signal(chip, data), "clr_n": signal(chip, clr),
        "q": output(q), "q_n": output(q_n),
    })


assert types["C-IC85"] == "74LS04"
assert nets["IC128.5"] == nets["J1.47"] == nets["C-J2.4"] == nets["C-IC85.5"]
for pin in ("C-IC84.2", "C-IC97.2", "C-IC83.2", "C-IC113.3", "C-IC113.11", "C-IC98.3"):
    assert nets[pin] == nets["C-IC85.6"] != nets["C-IC85.5"]
assert types["IC131"] == "74LS04"
assert types["IC133"] == "74LS08"
assert types["IC116"] == "74LS138"
assert types["IC115"] == "74LS20"
assert nets["IC130.10"] == "+5V"
assert nets["IC116.5"] == nets["J1.30"] == nets["IC130.9"] == nets["IC152.12"]
assert nets["IC130.3"] == nets["IC130.11"]
assert nets["IC130.5"] == nets["IC130.13"]
assert nets["IC129.10"] == "+5V"
assert nets["IC129.11"] == nets["IC148.13"]
assert nets["IC129.9"] == nets["IC152.2"]
assert nets["IC131.12"] == nets["IC152.3"]
assert nets["IC152.5"] == nets["IC162.1"] == nets["IC163.1"]
assert types["IC122"] == "74LS32"
assert types["IC162"] == types["IC163"] == "74LS174"
assert nets["IC122.8"] == nets["IC131.13"] == nets["IC162.9"] == nets["IC163.9"]
assert nets["IC122.9"] == "GND" and nets["IC122.10"] == nets["IC128.9"]
assert nets["IC152.9"] == nets["IC133.5"]
assert nets["IC133.4"] == nets["IC132.5"] and nets["IC133.6"] == nets["IC129.12"]
assert nets["IC152.11"] == nets["IC148.12"] == nets["IC132.3"]
symbols[nets["J1.30"]] = "v_active"
symbols[nets["IC162.1"]] = "rgb_en"
assert types["IC62"] == "74LS273"
for ic, kind in ((53, "74LS04"), (111, "74LS30"), (107, "74LS32"), (112, "74LS74"), (114, "74LS74"), (89, "74LS174"), (88, "74LS175")):
    assert types[f"C-IC{ic}"] == kind
assert types["C-IC51"] == "7400"
assert types["C-IC52"] == "74LS08" and types["C-IC27"] == "7410"
for ic in (28, 39, 40):
    assert types[f"C-IC{ic}"] == "74LS163A"
for path in (
    ("C-IC37.11", "C-J1.35", "J2.16", "IC113.1", "IC114.1"),
    ("C-IC112.8", "C-IC114.10"), ("C-IC88.3", "C-IC106.2", "C-IC106.4", "C-IC53.5"),
    ("C-IC106.3", "C-IC67.19"), ("C-IC106.6", "C-IC78.19"),
    ("C-IC114.11", "C-IC111.2", "IC146.13"), ("C-IC114.8", "C-IC89.4", "C-IC86.6", "C-IC107.2"),
    ("C-IC88.6", "C-IC52.13"), ("C-IC27.12", "C-IC19.5", "C-IC19.10"),
    ("C-IC27.1", "C-IC40.14"),
    ("IC115.13", "IC116.3", "IC145.14"), ("IC115.12", "IC116.4", "IC145.11", "IC130.12"),
    ("IC115.9", "IC145.13"), ("IC115.10", "IC145.12"), ("IC115.8", "IC130.2"),
    ("C-IC27.2", "C-IC52.11"), ("C-IC52.4", "C-IC51.3"), ("C-IC50.10", "C-IC60.11"),
    ("IC147.11", "C-IC53.9"), ("C-IC53.8", "C-IC112.3", "C-IC89.6"),
    ("C-IC111.8", "C-IC107.5"), ("C-IC107.6", "C-IC112.2"),
    ("C-IC107.4", "C-IC112.11", "IC146.11", "IC130.3"), ("C-IC112.12", "IC145.11"),
    ("C-IC112.5", "C-IC112.13", "C-IC98.13"), ("C-IC112.9", "C-IC89.13"),
    ("C-IC89.5", "C-IC88.4", "C-IC48.1", "C-IC60.1"), ("C-IC89.12", "C-IC88.13"), ("C-IC88.7", "C-IC51.5"),
    ("C-IC88.15", "C-IC51.4", "C-IC103.1", "C-IC104.1", "C-IC52.10", "C-IC52.12"),
    ("C-IC51.6", "C-IC28.1", "C-IC39.1", "C-IC40.1"),
    ("C-IC89.7", "C-IC88.5"), ("C-IC89.9", "IC148.12"), ("C-IC88.9", "IC148.14"),
):
    if len({nets[pin] for pin in path}) != 1:
        raise ValueError(f"Check raster path {path}")
symbols[nets["C-IC88.15"]] = "h1_q3"
symbols[nets["C-IC88.7"]] = "h1_q1"
if nets["C-IC88.7"] == nets["C-IC88.6"] or nets["C-IC27.13"] != "+5V":
    raise ValueError("Check IC88 complementary outputs and IC27 enable")
symbols[nets["C-IC88.6"]] = "~h1_q1"
for pin in ("C-IC114.13", "C-IC114.14", "C-IC112.1", "C-IC112.4", "C-IC112.10", "C-IC89.1", "C-IC88.1"):
    assert nets[pin] == "+5V"

assert nets["C-IC114.12"] == "GND"

symbols[nets["IC130.5"]] = "v_window"
parts = [counter(f"IC{chip}") for chip in (148, 147, 146, 145)]
parts.extend(flip_flop(chip, half) for chip, half in (
    ("IC128", "a"), ("IC128", "b"), ("IC129", "a"), ("IC129", "b"),
    ("IC130", "a"), ("IC130", "b"), ("IC132", "a"), ("IC132", "b"), ("IC152", "a"), ("IC152", "b"),
))
parts.extend((
    f"assign {signal('IC122', 8)} = {signal('IC122', 9)} | {signal('IC122', 10)};",
    f"assign {signal('IC133', 6)} = {signal('IC133', 4)} & {signal('IC133', 5)};",
))
for input_pin, output_pin in ((1, 2), (3, 4), (5, 6), (9, 8), (13, 12)):
    parts.append(f"assign {signal('IC131', output_pin)} = ~{signal('IC131', input_pin)};")
parts.append(
    f"assign {signal('IC133', 8)} = {signal('IC133', 9)} & {signal('IC133', 10)};"
)
parts.extend((
    f"assign {signal('IC115', 8)} = ~&{bus('IC115', (9, 10, 12, 13))};",
    f"assign {signal('IC116', 11)} = {signal('IC116', 4)} || {signal('IC116', 5)} || "
    f"!{signal('IC116', 6)} || {bus('IC116', (3, 2, 1))} != 3'd4;",
    f"assign {signal('IC133', 11)} = {signal('IC133', 12)} & {signal('IC133', 13)};",
    f"assign csync_n = {signal('R13', 2)};",
))
parts.append(instance("jt74273", "IC62", {
    "d": bus("IC62", (18, 17, 14, 13, 8, 7, 4, 3)),
    "q": bus("IC62", (19, 16, 15, 12, 9, 6, 5, 2)),
    "clk": signal("IC62", 11), "cl_b": signal("IC62", 1),
    "VDD": signal("IC62", 20), "VSS": signal("IC62", 10),
}))
parts.extend((
    f"assign h = {{{bus('IC147', (11, 12, 13, 14))}, {bus('IC148', (11, 12, 13, 14))}, {signal('IC128', 5)}}};",
    f"assign v = {{{bus('IC145', (11, 12, 13, 14))}, {bus('IC146', (11, 12, 13, 14))}, {signal('IC129', 5)}}};",
    f"assign ly = {bus('IC62', (9, 6, 12, 19, 16, 2, 5, 15))};",
    f"assign h_window_n = {signal('IC132', 8)};",
    f"assign h8_l = {signal('IC132', 5)};",
    f"assign copy_clk = ~{signal('C-IC85', 5)};",
    f"assign pxl = {signal('IC128', 9)};",
))

parts.extend((
    f"assign erase_window = {signal('C-IC52', 13)} ? {signal('C-IC52', 12)} : 2'b00;",
    f"assign pos_clear_n = {signal('C-IC51', 5)} ? ~{signal('C-IC51', 4)} : 2'b11;",
    f"assign strobe = ~{signal('C-IC53', 9)};",
    f"assign decode_n = ~&{bus('C-IC111', (1, 2, 3, 4, 5, 6, 11, 12))} | {signal('C-IC107', 4)};",
    f"always @(posedge {signal('C-IC89', 9)}) {{h3_q4, h3_q2, dot_clear_n}} <= {{v8_hold, strobe, line_enable}};",
    f"always @(posedge {signal('C-IC88', 9)}) bank_inhibit <= ~dot_clear_n;",
    f"always @(posedge {signal('C-IC88', 9)}) h1_q3 <= h3_q4;",
    f"always @(posedge {signal('C-IC88', 9)}) h1_q1 <= h3_q2;",
))
for name in symbols.values():
    if name.startswith("n_"):
        print(f"wire {name};")
print("\n".join(parts))
