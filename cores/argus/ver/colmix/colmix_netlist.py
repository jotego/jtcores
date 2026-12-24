import sys
import xml.etree.ElementTree as ET

xml = ET.parse(sys.argv[1])
nets = {(p.get("ref"), p.get("pin")): n.get("code")
        for n in xml.findall("nets/net") for p in n.findall("node")}
parts = {p.get("ref"): p.findtext("value") for p in xml.findall("components/comp")}
drivers = set()
loads = set()
lines = []


def pins(ic, numbers, output=False):
    result = []
    for pin in numbers:
        node = nets[f"IC{ic}", str(pin)]
        if output:
            if node in drivers:
                raise ValueError(f"Short at IC{ic}.{pin}")
            drivers.add(node)
        else:
            loads.add(node)
        result.append(f"mix_{node}")
    return "{" + ", ".join(reversed(result)) + "}"


def drive(ic, outputs, expr):
    lines.append(f"assign {pins(ic, outputs, True)} = {expr};")


palette_paths = [
    (28, 2, 68, 8), (28, 10, 68, 4), (28, 7, 68, 3), (28, 15, 68, 7),
    (123, 3, 80, 21), (123, 11, 94, 21),
    (90, 2, 91, 1), (90, 16, 91, 4), (91, 3, 92, 1),
    (102, 12, 103, 1), (102, 6, 103, 4), (102, 15, 103, 9), (76, 6, 103, 2),
    (102, 5, 117, 1), (102, 16, 117, 4), (103, 3, 104, 1), (117, 3, 118, 1),
    (104, 11, 160, 2), (118, 8, 161, 15),
]
palette_nets = set()
for src, out_pin, dst, in_pin in palette_paths:
    node = nets[f"IC{src}", str(out_pin)]
    if node != nets[f"IC{dst}", str(in_pin)] or node in palette_nets:
        raise ValueError(f"Check palette path IC{src}.{out_pin} to IC{dst}.{in_pin}")
    palette_nets.add(node)

for ic in (91, 103, 117, 92, 104, 118):
    for pin in (2, 5, 10, 13):
        ref = "IC103" if ic in (91, 103, 117) else f"IC{ic}"
        if nets[f"IC{ic}", str(pin)] != nets[ref, "2"]:
            raise ValueError(f"Check object enable or sign at IC{ic}.{pin}")

quad = ((1, 2, 3), (4, 5, 6), (9, 10, 8), (12, 13, 11))
for kind, chips in {
    "6116ASP-15": (80, 94), "74LS273": (90, 102), "74LS174": (162, 163),
    "74LS08": (76, 103, 117, 119, 120, 121, 149, 150, 151),
    "7408": (91, 105), "74LS86": (92, 104, 118, 134, 135, 136),
    "74LS283": (159, 160, 161), "74LS32": (77, 122), "74LS04": (137,),
}.items():
    for chip in chips:
        if parts[f"IC{chip}"] != kind:
            raise ValueError(f"Check IC{chip} type")
        if chip in (76, 77):
            continue
        if kind in ("74LS08", "7408", "74LS86", "74LS32"):
            op = {"74LS86": "^", "74LS32": "|"}.get(kind, "&")
            for a, b, y in quad:
                if (chip, y) not in ((105, 11), (122, 8)):
                    drive(chip, [y], op + pins(chip, [a, b]))
        elif kind == "74LS04":
            for pin in (1, 3, 13):
                drive(chip, [pin+1 if pin < 8 else pin-1], "~" + pins(chip, [pin]))
        elif kind == "74LS283":
            a = pins(chip, [5, 3, 14, 12])
            b = pins(chip, [6, 2, 15, 11])
            carry = pins(chip, [7])
            drive(chip, [4, 1, 13, 10, 9], f"{{1'b0,{a}}} + {{1'b0,{b}}} + {{4'd0,{carry}}}")

drive(76, [6], "obj_en")
drive(77, [8], "bg_en")
drive(80, [14, 15, 16, 17], "background[3:0]")
drive(94, [9, 10, 11, 13, 14, 15, 16, 17], "background[11:4]")
drive(90, [16, 5, 19, 2], "magnitude[3:0]")
drive(102, [15, 9, 12, 6, 16, 5, 19, 2], "magnitude[11:4]")
drive(90, [15, 9, 12], "subtract")
lo = pins(162, [3, 4, 6, 14, 13, 11])
hi = pins(163, [3, 4, 6, 14, 13, 11])
if loads != drivers:
    raise ValueError(f"Open mixer nets {sorted(loads ^ drivers)}")
for node in sorted(loads):
    print(f"wire mix_{node};")
print(*lines, sep="\n")
print(f"wire [11:0] gate_px = {{{hi}, {lo}}};")
