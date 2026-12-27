import sys
import xml.etree.ElementTree as ET


xml = ET.parse(sys.argv[1])
nets = {
    (p.get("ref"), int(p.get("pin"))): n.get("code")
    for n in xml.findall("nets/net") for p in n.findall("node") if p.get("pin").isdigit()
}
types = {p.get("ref"): p.findtext("value") for p in xml.findall("components/comp")}
drivers = {}
loads = set()
logic = []


def net(chip, pin):
    return nets[f"IC{chip}" if isinstance(chip, int) else chip, pin]


def source(chip, pin, signal):
    node = net(chip, pin)
    if node in drivers:
        raise ValueError(f"Short at IC{chip}.{pin} between {drivers[node]} and {signal}")
    drivers[node] = signal


def wire(chip, pin):
    node = net(chip, pin)
    loads.add(node)
    return f"pair_{node}"


def common(*pins):
    if len({net(*p) for p in pins}) != 1:
        raise ValueError(f"Check schematic path {pins}")


def gate(chip, out, op, *pins):
    source(chip, out, op + "{" + ",".join(wire(chip, p) for p in pins) + "}")


banks = ((5, 6, 15, 30), (31, 42, 43, 55))
for device, chips in {
    "74LS273": (68, 79), "74LS157": (105, 92, 64), "74LS245": (67, 78),
    "74LS86": (41,), "74LS04": (53, 85), "74LS32": (106, 14), "7410": (27,),
    "7400": (51,), "74LS175": (88,), "74LS20": (58,), "74LS08": (19, 52), "74LS163A": (40,), "HM6264P-15": sum(banks, ()),
}.items():
    for chip in chips:
        if types[f"IC{chip}"] != device:
            raise ValueError(f"Check IC{chip} type")

source(68, 20, "1'b1")
source(68, 10, "1'b0")
common((68, 20), (68, 1), (79, 1), (79, 20))
common((68, 10), (79, 10), (67, 1), (78, 1), (105, 15), (92, 15))
for chip, pin, signal in (
    (40, 14, "x0"), (52, 8, "fx"), (106, 2, "inhibit"), (40, 2, "pos_clk"),
    (88, 15, "row_sel"), (88, 6, "~pos_window"), (39, 14, "x8"), (54, 7, "ld1"),
):
    source(chip, pin, signal)

common((40, 2), (52, 3))
common((27, 13), (68, 20))
common((88, 3), (106, 2), (106, 4))
common((88, 6), (52, 13))
common((88, 3), (53, 5))
common((53, 6), *((chip, 22) for group in banks for chip in group))
gate(53, 6, "~", 5)
common((88, 15), (52, 12))
common((27, 1), (40, 14))
common((27, 2), (52, 11))
common((27, 12), (19, 5), (19, 10))
common((51, 11), (53, 3))
common((53, 4), (27, 5), (27, 10))
gate(51, 11, "~&", 12, 13)
gate(53, 4, "~", 3)
gate(52, 11, "&", 12, 13)
gate(27, 12, "~&", 1, 2, 13)
for i, pin in enumerate((12, 4, 7, 9)):
    common((64, pin), (58, (5, 1, 2, 4)[i]))
    source(64, pin, f"px[{i}]")
attributes = set()
for bit, pin in enumerate((11, 12, 13, 15, 16, 17, 18, 19)):
    for group, signal in zip(banks, ("da", "db")):
        common(*((chip, pin) for chip in group))
        source(group[0], pin, f"{signal}[{bit}]")
    pa = (7, 5, 3, 2, 4, 6, 8, 9)[bit]
    pb = (7, 8, 4, 2, 6, 9, 5, 3)[bit]
    common((5, pin), (67, pa))
    common((31, pin), (78, pb))
    common((67, 20-pa), (78, 20-pb))
    if bit < 4:
        common((67, 20-pa), (64, (12, 4, 7, 9)[bit]))
    else:
        attributes.add(net(67, 20-pa))

gate(41, 3, "^", 1, 2)
for pin, out in ((1, 2), (3, 4), (11, 10)):
    gate(85, out, "~", pin)
gate(106, 3, "|", 1, 2)
gate(106, 6, "|", 4, 5)
gate(58, 6, "~&", 1, 2, 4, 5)
gate(27, 6, "~&", 3, 4, 5)
gate(27, 8, "~&", 9, 10, 11)
gate(19, 8, "&", 9, 10)
gate(19, 6, "&", 4, 5)
gate(14, 8, "|", 9, 10)
gate(14, 6, "|", 4, 5)
for chip in (68, 79):
    common((40, 14), (chip, 11))
    for d, q in zip((3, 4, 7, 8, 13, 14, 17, 18), (2, 5, 6, 9, 12, 15, 16, 19)):
        signal = f"q{chip}_{q}"
        logic.extend((f"reg {signal};", f"always @(posedge {wire(chip, 11)}) {signal} <= {wire(chip, d)};"))
        source(chip, q, signal)
for chip in (105, 92):
    for a, b, y in ((2, 3, 4), (5, 6, 7), (11, 10, 9), (14, 13, 12)):
        source(chip, y, f"{wire(chip, 1)} ? {wire(chip, b)} : {wire(chip, a)}")
for group in banks:
    common(*((chip, 27) for chip in group))
vl = ", ".join(wire("J2", pin) for pin in range(38, 22, -2))
enable = ", ".join(wire(chip, 19) for chip in (78, 67))
ram_oe_n = wire(55, 22)
write = ", ".join(wire(chip, 27) for chip in (31, 5))
if len(attributes) != 4 or attributes.intersection(drivers):
    raise ValueError("Short on the upper object write data lines")
if loads - drivers.keys():
    raise ValueError(f"Missing sources for nets {sorted(loads - drivers.keys())}")
for node in sorted(loads):
    print(f"wire pair_{node};")
for line in logic:
    print(line)
for node in sorted(loads):
    print(f"assign pair_{node} = {drivers[node]};")
print(f"wire [7:0] gate_vl = {{{vl}}};")
print(f"wire [1:0] gate_drive = ~{{{enable}}};")
print(f"wire [1:0] gate_we = ~{{{write}}};")
print(f"wire gate_ram_oe_n = {ram_oe_n};")
print(f"wire gate_keep = {wire(27, 12)};")
print(f"wire gate_qualify = {wire(53, 4)};")
