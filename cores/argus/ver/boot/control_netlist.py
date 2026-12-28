import sys
import xml.etree.ElementTree as ET

xml = ET.parse(sys.argv[1])
types = {p.get("ref"): p.findtext("value") for p in xml.findall("components/comp")}
nets = {
    p.get("ref") + "." + p.get("pin"): n.get("code")
    for n in xml.findall("nets/net") for p in n.findall("node")
}

for part, expected in {
    "C-DSW1": "KSD08", "C-IC23": "74LS245", "C-IC33": "74LS245",
    "C-IC32": "Z80B", "C-IC35": "74LS139", "C-IC36": "74LS138",
    "C-IC26": "74LS174", "C-IC3": "74LS08", "C-IC52": "74LS08",
    "V-IC83": "74LS32",
}.items():
    if types[part] != expected:
        raise ValueError(f"Check type of {part}")


def common(pins):
    values = {nets[pin] for pin in pins.split()}
    if len(values) != 1:
        raise ValueError(f"Check continuity at {pins}")
    return values.pop()


groups = (
    "C-DSW1.8 C-IC23.1 C-IC23.10 C-IC26.8",
    "C-SIP5.1 C-IC23.20 C-IC26.16",
    "C-DSW1.9 C-SIP5.4 C-IC23.16",
    "C-IC23.4 C-IC33.16", "C-IC33.4 C-IC32.14",
    "C-IC36.12 C-IC23.19", "C-IC36.1 C-IC35.2", "C-IC36.2 C-IC35.3",
    "C-IC36.3 C-IC93.16 C-IC94.4",
    "C-IC35.1 C-IC107.11", "C-IC35.5 C-IC26.9",
    "C-IC32.13 C-IC33.2", "C-IC33.18 C-IC26.3",
    "C-IC26.2 C-IC3.5 C-IC52.9", "C-IC26.1 C-IC45.6",
    "C-IC3.6 C-IC101.2 C-IC101.5 C-IC101.10 C-IC101.13 C-IC102.2 C-IC102.5 C-IC102.10 C-IC102.13",
)
if len(set(map(common, groups))) != len(groups):
    raise ValueError("Short in the DIP or C201 path")
orientation = common("C-IC26.2 C-J2.1 V-J1.50 V-IC83.2 V-IC83.4 V-IC83.13")
if orientation in {nets[p] for p in ("C-IC26.8", "C-IC26.16", "C-IC51.5", "C-IC52.8", "C-IC53.6")}:
    raise ValueError("Check W2_1 against the rails and the open measurements")


def check_ribbons():
    for cpu, video in ((1, 2), (2, 1)):
        for pin in range(1, 51):
            common(f"C-J{cpu}.{pin} V-J{video}.{51 - pin}")


def check_cabinet():
    player_bus = (15, 13, 14, 16, 12, 11)
    common("C-SIP8.9 C-IC18.16 C-SIP5.1")
    channels = (
        (16, 14, ("17", "16", "15", "14", "13", "12"), player_bus),
        (17, 13, ("U", "T", "S", "R", "P", "N"), player_bus),
        (18, 15, (None, None, "M", "11", "9", "K"), (None, None, 14, 16, 17, 18)),
    )
    pins = ((2, 3), (4, 5), (6, 7), (10, 9), (12, 11), (14, 13))
    paths = ["C-IC33.10", "C-IC33.20"] + [f"C-IC33.{p}" for p in range(11, 19)]
    for chip, select, contacts, bus in channels:
        if types[f"C-IC{chip}"] != "74LS367":
            raise ValueError(f"Check type of IC{chip}")
        paths.append(f"C-IC{chip}.1 C-IC{chip}.15 C-IC36.{select}")
        for index, ((ip, op), contact, data) in enumerate(zip(pins, contacts, bus)):
            series = 10 + 6 * (chip - 16) + index
            terminal = f"C-R{series}.2"
            if contact:
                terminal += f" C-J3.{contact}"
            if chip == 18:
                terminal += f" C-R{40 + index}.2"
                if index != 3:
                    paths.append(f"C-R{40 + index}.1 C-SIP8.{8 - index}")
                else:
                    paths.append("C-R43.1")
            paths.extend((terminal, f"C-R{series}.1 C-IC{chip}.{ip}"))
            if data:
                common(f"C-IC{chip}.{op} C-IC33.{data}")
    if len(set(map(common, paths))) != len(paths):
        raise ValueError("Short in the cabinet input paths")


check_ribbons()
check_cabinet()


def check_video():
    paths = (
        "V-IC128.9 V-IC105.12 V-IC122.10 C-IC52.2",
        "V-IC122.8 V-IC64.3 V-IC64.11 V-IC74.3 V-IC74.11 V-IC90.11 V-IC102.11 V-IC162.9 V-IC163.9",
        "C-IC52.3 C-IC60.2 C-IC48.2 C-IC40.2 C-IC28.2 C-IC90.2 C-IC91.2",
        "C-IC85.6 C-IC83.2 C-IC84.2 C-IC97.2 C-IC98.3 C-IC99.9 C-IC113.3 C-IC106.9",
        "C-IC98.5 C-IC106.10", "C-IC106.8 C-IC71.21", "C-IC98.6 C-IC107.1",
        "C-IC114.8 C-IC86.6 C-IC107.2 C-IC89.4", "C-IC89.5 C-IC88.4 C-IC48.1 C-IC60.1",
        "C-IC58.8 C-IC84.7 C-IC84.10 C-IC53.11", "C-IC53.10 C-IC52.5",
        "V-IC64.5 V-IC65.13 V-IC78.11 V-IC95.10", "V-ROM14.14 V-ROM14.20 V-ROM14.22 V-IC1.10 V-Cfil2.1 V-IC112.10 V-Cdec77.2",
        "C-IC52.6 C-IC106.12", "C-IC106.11 C-IC97.7 C-IC97.10 C-IC85.13",
        "C-IC35.12 C-IC37.5", "C-IC37.11 V-IC75.5 V-IC75.10 V-IC113.1 V-IC114.1",
        "C-IC37.12 V-IC65.1", "V-IC65.4 V-IC83.10", "V-IC83.8 V-IC35.1",
        "C-IC59.3 V-IC123.5 V-IC123.10 V-IC95.1", "V-IC75.3 V-IC88.21", "V-IC75.11 V-IC100.21",
        "C-IC37.3 V-IC123.9 V-IC137.5", "V-IC137.6 V-IC123.4",
        "V-IC123.6 V-IC123.1 V-IC79.19", "V-IC123.8 V-IC123.12 V-IC93.19",
        "V-IC123.3 V-IC80.21", "V-IC123.11 V-IC94.21",
        "V-IC75.6 V-IC89.19", "V-IC75.8 V-IC101.19", "V-IC78.9 V-IC75.9",
        "C-J2.38 V-IC74.12", "V-IC115.6 V-IC74.2", "V-IC74.5 V-IC76.10",
        "V-IC74.9 V-IC73.5", "V-IC64.9 V-IC73.4", "V-IC73.6 V-IC76.4",
        "V-IC78.10 V-IC76.5", "V-IC76.6 V-IC76.9", "V-IC76.8 V-IC76.12 V-IC78.13",
        "V-IC90.6 V-IC76.13", "V-IC76.11 V-IC77.9", "V-IC78.12 V-IC77.10",
        "V-IC77.8 V-IC149.1 V-IC150.1 V-IC151.1",
    )
    if len(set(map(common, paths))) != len(paths):
        raise ValueError("Short in object or video control")
    for source, rejected in (("C-IC53.11", "C-IC47.9 C-IC62.5"), ("V-IC78.11", "V-IC66.6")):
        if any(nets[source] == nets[pin] for pin in rejected.split()):
            raise ValueError(f"Unexpected continuity at {source}")
    bus = (16, 14, 12, 11, 13, 15, 17, 18)
    ram = (9, 10, 11, 13, 14, 15, 16, 17)
    for bit, pin in enumerate(bus):
        cpu = f"C-IC33.{pin}"
        for trans, store, latch in ((101, 100, 102), (89, 88, 90)):
            port = (7, 8, 9, 6, 5, 4, 3, 2)[bit]
            common(f"{cpu} V-IC{trans}.{port}")
            data = ram[bit]
            target = (14, 8, 13, 7, 17, 4, 18, 3)[bit]
            common(f"V-IC{trans}.{20-port} V-IC{store}.{data} V-IC{latch}.{target}")
        port = (8, 9, 7, 6, 2, 3, 4, 5)[bit]
        common(f"{cpu} V-IC93.{port}")
        common(f"V-IC93.{20-port} V-IC94.{ram[bit]}")
        if bit >= 4:
            common(f"{cpu} V-IC79.{9-bit}")
            common(f"V-IC79.{11+bit} V-IC80.{ram[bit]}")
    print("PASS object clocks, layer control and palette paths")


def check_dac():
    pins = ((3, 2), (4, 5), (6, 7), (14, 15), (13, 12), (11, 10))
    paths = ["V-IC133.11 V-R13.2", "V-R13.1 V-J1.20 C-J2.31 C-R4.2", "C-R4.1 C-J3.H"]
    for lane, (first, contact, series, edge) in enumerate(((5, 24, 2, "7"), (1, 26, 1, "6"), (9, 22, 3, "F"))):
        ram, data = ((80, (14, 15, 16, 17)), (94, (9, 10, 11, 13)), (94, (14, 15, 16, 17)))[lane]
        sign = (15, 9, 12)[lane]
        paths.append(f"V-IC90.{sign} V-IC{159+lane}.7")
        common_end = 2 if lane == 2 else 1
        output = f"V-J1.{contact} C-J2.{51-contact} C-R{series}.2"
        paths.append(f"C-R{series}.1 C-J3.{edge}")
        for bit, value in enumerate(("2k2", "1k", "470", "220")):
            reg, pos = divmod(4*lane + bit, 6)
            d, q = pins[pos]
            gate_in, gate = ((2, 3), (5, 6), (9, 8), (12, 11))[bit]
            operand, result = ((5, 4), (3, 1), (14, 13), (12, 10))[bit]
            resistor = f"V-R{first+bit}"
            if types[resistor] != value:
                raise ValueError(f"Check DAC weight at {resistor}")
            paths.append(f"V-IC{ram}.{data[bit]} V-IC{149+lane}.{gate_in}")
            paths.append(f"V-IC{149+lane}.{gate} V-IC{159+lane}.{operand}")
            paths.append(f"V-IC{159+lane}.{result} V-IC{134+lane}.{gate_in}")
            paths.append(f"V-IC{134+lane}.{gate} V-IC{119+lane}.{gate_in}")
            paths.append(f"V-IC{119+lane}.{gate} V-IC{162+reg}.{d}")
            paths.append(f"V-IC{162+reg}.{q} {resistor}.{3-common_end}")
            output += f" {resistor}.{common_end}"
        paths.append(output)
    if len(set(map(common, paths))) != len(paths):
        raise ValueError("Short in DAC or sync output")
    print("PASS 12 palette paths through adders, output registers, DAC weights, ribbon and edge contacts, plus sync")


if sys.argv[2:] == ["--video"]:
    check_video()
    check_dac()
