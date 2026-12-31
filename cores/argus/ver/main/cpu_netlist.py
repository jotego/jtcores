import sys
import xml.etree.ElementTree as ET

xml = ET.parse(sys.argv[1])
nets = {
    (p.get("ref"), int(p.get("pin"))): n.get("name")
    for n in xml.findall("nets/net") for p in n.findall("node")
    if p.get("pin").isdigit()
}
types = {p.get("ref"): p.findtext("value") for p in xml.findall("components/comp")}
names = {"+5V": "1'b1", "GND": "1'b0"}
drivers = {}
logic = []


def net(chip, pin):
    ref = f"IC{chip}" if isinstance(chip, int) else chip
    return nets[ref, pin]


def wire(chip, pin):
    key = net(chip, pin)
    if key not in names:
        names[key] = f"n_{chip}_{pin}"
    return names[key]


def drive(chip, pin, expr, reg=False):
    key = net(chip, pin)
    if key in drivers or key in ("+5V", "GND"):
        raise ValueError(f"Multiple drivers on {key}")
    drivers[key] = reg
    name = wire(chip, pin)
    logic.append(expr.format(q=name) if reg else f"assign {name} = {expr};")


def bus(chip, pins):
    return "{" + ",".join(wire(chip, i) for i in pins) + "}"


def gate(chip, out, op, a, b):
    drive(chip, out, f"{wire(chip, a)} {op} {wire(chip, b)}")


def ls138(chip, outputs):
    disable = f"{wire(chip,4)} || {wire(chip,5)} || !{wire(chip,6)}"
    for k in outputs:
        drive(chip, 15-k, f"{disable} || {bus(chip,[3,2,1])} != 3'd{k}")


def decoder(chip, en, a, b, pins):
    for k, pin in enumerate(pins):
        drive(chip, pin, f"{wire(chip, en)} || {bus(chip, (b,a))} != 2'd{k}")


for kind, chips in {
    "74LS74": [4, 38, 98, 112, 113], "74LS14": [45], "74LS04": [47, 56], "74LS08": [3, 19, 82],
    "74LS30": [111], "74LS32": [14, 57, 59, 106, 107], "74LS139": [35, 72], "74LS174": [25],
    "74LS245": [23, 24, 33, 34, 70, 93, 94, 95, 96], "74LS138": [36, 37, 86], "74LS367A": [46],
    "27256": [44, 69, 80, "ROM3"],
}.items():
    for chip in chips:
        if types[f"IC{chip}" if isinstance(chip, int) else chip] != kind:
            raise ValueError(f"Check type of {chip}")

if wire(81, 26) != "1'b1":
    raise ValueError("Check IC81 CS2")
for chip in (93, 95, 94, 96):
    if wire(chip, 19 if chip in (93, 95) else 1) != "1'b0":
        raise ValueError(f"Check IC{chip} enable or direction")

for i, (chip, pin) in enumerate([(84, 14), (84, 13), (84, 12), (84, 11),
                                 (97, 14), (97, 13), (97, 12), (97, 11),
                                 (83, 14), (83, 13), (83, 12)]):
    drive(chip, pin, f"counters[{i}]")


cpu_drives = {}


def transceiver(local, remote, last):
    for pin in range(2, last+1):
        if net(local, 20-pin) != net(remote, pin):
            raise ValueError(f"Check schematic continuity between IC{local} and IC{remote} at {pin}")
        source = cpu_drives[net(local, pin)]
        drive(local, 20-pin, f"{wire(remote,19)} ? {source} : {wire(remote,20-pin)}")


def shared_pin(pin, cpu):
    for chip, last in ((93, 9), (95, 8)):
        for p in range(2, last+1):
            if net(32, pin) == net(chip, p):
                cpu_drives[net(32, pin)] = cpu
                drive(32, pin, f"{wire(chip,1)} ? {cpu} : {wire(chip,20-p)}")
                return
    raise ValueError(f"Check address or strobe on IC32.{pin}")


for i, pin in enumerate([*range(30, 41), 1, 2, 3, 4, 5]):
    if i < 13:
        shared_pin(pin, f"addr[{i}]")
    else:
        drive(32, pin, f"addr[{i}]")
for pin, value in [(19, "mreq_n"), (20, "iorq_n"), (21, "rd_n"), (22, "wr_n"),
                   (27, "m1_n"), (28, "rfsh_n")]:
    if pin in (21, 22):
        shared_pin(pin, value)
    else:
        drive(32, pin, value)
data = [14, 15, 12, 8, 7, 9, 10, 13]
for i, pin in enumerate(data):
    drive(32, pin, f"dout[{i}]")

buffered = {net(33, p): net(33, 20-p) for p in range(2, 10)}
for bank, chip, enable in ((1, 23, 12), (2, 24, 11)):
    if net(chip, 1) != "GND" or net(chip, 19) != net(36, enable):
        raise ValueError(f"Check IC{chip} direction and enable")
    for bit, bpin in enumerate((16, 14, 12, 11, 13, 15, 17, 18)):
        contact = net(f"DSW{bank}", bit+9)
        if contact != net(chip, bpin) or net(chip, 20-bpin) != buffered[net(32, data[bit])]:
            raise ValueError(f"Check DSW{bank} to D{bit}")

for pin in range(2, 10):
    for sip, chip in ((5, 23), (7, 24)):
        if net(f"SIP{sip}", pin) != net(chip, 20-pin):
            raise ValueError(f"Check SIP{sip}.{pin} at IC{chip}")
    for sip, chip in ((6, 24), (9, 33)):
        connected = net(f"SIP{sip}", pin) == net(chip, pin)
        if connected != ((sip, pin) != (9, 8)):
            raise ValueError(f"Check SIP{sip}.{pin} at IC{chip}")

for i, o in [(11, 10), (13, 12)]:
    drive(47, o, "~" + wire(47, i))
gate(14, 11, "|", 12, 13)
for cl, d, clk, pre, q in [(1, 2, 3, 4, 5), (13, 12, 11, 10, 9)]:
    if wire(38, cl) != "1'b1":
        raise ValueError("Check IC38 clear")
    pr = wire(38, pre)
    drive(38, q, f"always @(posedge {wire(38, clk)} or negedge {pr}) "
                 f"{{q}} <= !{pr} || {wire(38, d)};", True)
gate(19, 3, "&", 1, 2)
if wire(34, 1) != "1'b0":
    raise ValueError("Check vector direction")
vector = {net(34, i): wire(34, 20-i) for i in range(2, 10)}
logic.append("assign ref_vector = {" + ",".join(vector[net(32, p)] for p in reversed(data)) + "};")
logic.append(f"assign ref_int_n = {wire(32,16)};")
logic.append(f"assign ref_ack = !{wire(34,19)};")

for pin in range(2, 10):
    drive(33, 20-pin, wire(33, pin))
transceiver(93, 94, 9)
transceiver(95, 96, 8)
if any(wire(46, pin) != "1'b0" for pin in (1, 15)):
    raise ValueError("Check IC46 enables")
if (wire(96, 18), wire(96, 17), wire(96, 1)) != ("1'b0", "1'b1", "1'b0"):
    raise ValueError("Check IC96 read and write strobes")
for path in (
    [(96, 2), (95, 18), (36, 4), (107, 10)],
    [(96, 3), (95, 17), (107, 13)],
    [(85, 6), (83, 2), (84, 2), (97, 2), (98, 3), (99, 9), (106, 9), (113, 3), (113, 11)],
    [(46, 11), (70, 19), (85, 9), (94, 19), (96, 19), (98, 2)],
    [(107, 3), (82, 5), (83, 9), (97, 9)],
    [(86, 1), (84, 14)], [(86, 2), (84, 13)], [(86, 3), (84, 12)],
    [(46, 14), ("J1", 31)], [(46, 13), (32, 6), ("R39", 1)],
    [(46, 7), (4, 3), (4, 11)], [(45, 5), (45, 10)], [(25, 1), (26, 1)],
    [(32, 19), (46, 10)], [(46, 9), (57, 13), (4, 2)],
    [(38, 3), (111, 5)], [(47, 11), (111, 6)],
    [(47, 10), (38, 11), (34, 13), (47, 13)], [(47, 12), (34, 11)],
    [(89, 9), ("J2", 10)],
    [(112, 2), (107, 6)], [(112, 3), (89, 6)], [(112, 11), (110, 3)],
    [(46, 6), (46, 14)], [(4, 5), (4, 12)], [(4, 9), (3, 1)], [(4, 6), (3, 2)],
    [(98, 5), (106, 10)], [(107, 2), (86, 6)],
    [(35, 14), (95, 13), (96, 7)], [(35, 13), (95, 12), (96, 8)],
    [(35, 12), (37, 5)], [(35, 11), (59, 1)],
    [(35, 10), (59, 4)], [(35, 9), (59, 9)],
    [(59, 2), (59, 5), (59, 10), (59, 11)],
    [(97, 15), (83, 7), (83, 10)],
    [(83, 15), (113, 12)],
    [(113, 8), (98, 10)],
    [(112, 5), (112, 13), (98, 13)],
    [(111, 8), (107, 5)],
    [(57, 6), (82, 1)],
    [(82, 3), (81, 20)],
    [(46, 5), (82, 13), (82, 2), (93, 1), (95, 1)],
):
    if len({net(*pin) for pin in path}) != 1:
        raise ValueError(f"Check schematic continuity along {path}")
vertical = [net("J2", 3 + 2 * bit) for bit in range(9)]
if len(set(vertical)) != 9:
    raise ValueError("Check vertical counter bit isolation")
for bit in (7, 8):
    drive("J2", 3 + 2 * bit, f"v[{bit}]")
for bit, pin in enumerate((13, 14, 17, 18, 3, 4, 7, 8)):
    if net(110, pin) != vertical[bit]:
        raise ValueError(f"Check V{bit} at IC110.{pin}")
if net(112, 12) != vertical[8]:
    raise ValueError("Check V8 at IC112.12")
inputs = [vertical.index(net(111, pin)) for pin in (1, 2, 3, 4, 5, 6, 11, 12)]
if inputs != [3, 2, 1, 0, 7, 8, 6, 5]:
    raise ValueError(f"Check IC111 input order: {inputs}")
asserted = [line for line in range(220, 512) if all(line & (1 << bit) for bit in inputs)]
if asserted != [495, 511]:
    raise ValueError(f"Check IC111 decode: {asserted}")
if net(112, 3) == net(110, 11):
    raise ValueError("Check IC112A clock isolation")
if net(106, 10) == net(96, 19):
    raise ValueError("Check IC106 isolation from bus grant")
if net(32, 6) in {net(46, 7), net(45, 12), net(4, 9)}:
    raise ValueError("Check CPU clock isolation from the auxiliary clock and WAIT")
drive(32, 23, "busak_n")
drive(98, 9, "list_req_n")
for i, o in [(2, 3), (4, 5), (10, 9), (12, 11)]:
    drive(46, o, wire(46, i))
drive(56, 8, "~" + wire(56, 9))
gate(107, 8, "|", 9, 10)
logic.append(f"assign ref_busrq_n = {wire(32,25)};")
logic.append(f"assign ref_grant_n = {{{wire(70,19)}, {wire(94,19)}, {wire(96,19)}}};")
logic.append(f"assign ref_db_dir = {wire(33,1)};")
if any(net(4, pin) != "+5V" for pin in (1, 4, 10, 13)):
    raise ValueError("Check IC4 asynchronous inputs")
drive(46, 6, "wait_clk")
drive(46, 7, wire(46, 6))
for d, clk, q in ((2, 3, 5), (12, 11, 9)):
    drive(4, q, f"always @(posedge {wire(4, clk)}) {{q}} <= {wire(4, d)};", True)
drive(4, 6, "~" + wire(4, 5))
gate(3, 3, "&", 1, 2)
drive(45, 12, "~" + wire(45, 13))
logic.append(f"assign ref_wait_n = {wire(32,24)};")
for i, o in [(13, 12), (11, 10)]:
    drive(56, o, "~" + wire(56, i))
gate(57, 11, "|", 12, 13)
gate(57, 8, "|", 9, 10)
decoder(72, 15, 14, 13, [12, 11, 10, 9])
gate(82, 8, "&", 9, 10)
gate(57, 3, "|", 1, 2)
gate(57, 6, "|", 4, 5)
gate(82, 3, "&", 1, 2)
logic.append(f"assign ref_ram_enable = !{wire(81,20)};")
logic.append(f"assign ref_addr_dir = {wire(95,1)};")
logic.append(f"assign ref_ram_addr = {bus(81,[2,23,21,24,25,3,4,5,6,7,8,9,10])};")
logic.append(f"assign ref_ram_ctrl = {bus(81,[27,22])};")
gate(59, 11, "|", 12, 13)
decoder(72, 1, 2, 3, [4, 5, 6])
if net(37, 4) != net(59, 11):
    raise ValueError("Check IC37 page enable")
if net(35, 15) != "GND":
    raise ValueError("Check IC35B enable")
decoder(35, 15, 14, 13, [12, 11, 10, 9])
for y, a, b in [(3, 1, 2), (6, 4, 5), (8, 9, 10)]:
    gate(59, y, "|", a, b)
logic.append(f"assign candidate_pages = ~{bus('J1', [41, 39, 37])};")
ls138(37, (0, 2))
ls138(36, (3, 4))
logic.append(f"assign dip_select = ~{{{wire(24,19)}, {wire(23,19)}}};")
gate(107, 11, "|", 12, 13)
decoder(35, 1, 2, 3, [4, 5, 6])
drive(25, 1, "!rst")
for q, d in [(10, 11), (12, 13), (15, 14)]:
    drive(25, q, f"always @(posedge {wire(25,9)} or negedge {wire(25,1)}) "
                 f"{{q}} <= {wire(25,1)} && {wire(25,d)};", True)

for k, chip in enumerate([44, "ROM3", 69, 80]):
    pins = [27, 26, 2, 23, 21, 24, 25, 3, 4, 5, 6, 7, 8, 9, 10]
    logic.append(f"assign ce[{k}] = !{wire(chip,20)};")
    logic.append(f"assign chip_addr[{k}] = {bus(chip, pins)};")
logic.append(f"assign candidate_ctrl = ~{bus(35, [6,5,4])};")
logic.append(f"assign high_page = !{wire(57,6)};")
logic.append(f"assign candidate_inputs = {wire(36,6)} && !{wire(36,5)} && !{wire(36,4)};")
logic.append(f"assign periph_page = !{wire(59,11)};")
for key, name in names.items():
    if name.startswith("n_"):
        if key not in drivers:
            raise ValueError(f"No driver for {key}")
        print(("reg " if drivers[key] else "wire ") + name + ";")
print("\n".join(logic))
