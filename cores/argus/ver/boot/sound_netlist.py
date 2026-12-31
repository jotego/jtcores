import hashlib
import pathlib
import sys
import xml.etree.ElementTree as ET
import zipfile


xml = ET.parse(sys.argv[1])
nets = {
    node.get("ref").removeprefix("C-") + "." + node.get("pin"): net.get("code")
    for net in xml.findall("nets/net") for node in net.findall("node")
}
types = {part.get("ref").removeprefix("C-"): part.findtext("value") for part in xml.findall("components/comp")}


def net(pin):
    return nets["IC" + pin]


def connected(*pins):
    if len(set(map(net, pins))) != 1:
        raise ValueError(f"Check schematic continuity at {pins}")


def bus(cpu, devices):
    ref = [net(f"7.{pin}") for pin in cpu]
    if len(set(ref)) != len(ref):
        raise ValueError("Shorted Z80 bus")
    for device, pins in devices.items():
        for i, pin in enumerate(pins):
            connected(f"7.{cpu[i]}", f"{device}.{pin}")
    return ref


for pin in ("IC88.9", "J2.6", "V-J1.45", "V-IC148.14"):
    if nets[pin] != net("1.5"):
        raise ValueError(f"Check H1 audio clock at {pin}")
h0 = net("85.5")
pxl = nets["V-IC148.2"]
if types["V-IC148"] != "74LS161A" or any(nets[p] != h0 for p in ("V-IC148.7", "V-IC148.10", "V-IC128.5")):
    raise ValueError("Check H0 enable of the H1 counter")
if pxl != nets["V-IC128.9"] or pxl != nets["V-IC128.3"]:
    raise ValueError("Check pixel clock on H0 and H1")


for chip, device in {
    1: "74LS04", 2: "74LS139", 3: "74LS08", 7: "D780C-1", 8: "YM2203C",
    14: "74LS32", 19: "74LS08", 20: "D27128A", 21: "HY2116-10",
    22: "74LS374", 26: "74LS174", 32: "Z80B", 33: "74LS245", 35: "74LS139", 47: "74LS04",
}.items():
    if types[f"IC{chip}"] != device:
        raise ValueError(f"Check type of IC{chip}")

for group in (
    "22.11 35.4", "26.9 35.5", "35.2 36.1", "35.3 36.2", "35.1 107.11",
    "7.19 2.15", "7.20 2.1", "7.4 2.14", "7.5 2.13", "2.12 3.10",
    "2.11 3.9", "3.8 20.20", "2.10 21.18", "2.9 14.2", "2.2 7.37",
    "2.3 7.29 8.1 8.17", "2.4 8.34", "14.1 7.21 20.22 21.20 8.36",
    "7.22 21.21 8.35", "14.3 22.1", "8.37 7.30", "7.16 8.25",
    "1.4 7.6", "1.6 8.38", "1.8 7.26 8.24", "26.5 47.1", "47.2 19.13",
    "19.12 26.1 25.1", "26.13 25.13 16.7", "19.11 1.11", "1.10 1.9", "8.39 10.5", "8.22 10.3",
    "8.23 10.4", "7.24 7.25 7.11 7.17 8.21 20.1 20.28", "26.4 33.13",
):
    connected(*group.split())

for pin, group in (("1.1", ("X1.2", "Rosc1.2", "Cosc2.2")), ("1.2", ("X1.1", "Rosc1.1", "Cosc1.1", "IC1.3"))):
    if any(nets[p] != net(pin) for p in group):
        raise ValueError(f"Check the audio crystal network at IC{pin}")
if types["X1"] != "4 MHz" or net("1.1") == net("1.2"):
    raise ValueError("Check the audio crystal and its feedback path")
connected("20.14", "7.29")

if net("20.27") in (net("20.14"), net("20.28")):
    raise ValueError("Check audio EPROM /PGM against the supply rails")
if net("7.4") != nets["JP1.1"] or net("20.27") != nets["JP1.2"]:
    raise ValueError("Check audio EPROM jumper wiring between SA14 and /PGM")
if types["JP1"] != "SolderJumper_2_Open" or nets["JP1.2"] == nets["JP1.1"]:
    raise ValueError("Check audio EPROM /PGM and the open jumper JP1")
print("Audio EPROM /PGM reaches JP1.2 and SA14 reaches JP1.1. Bias unresolved. Assuming read mode.")

data = bus([14, 15, 12, 8, 7, 9, 10, 13], {
    8: [40, 2, 3, 4, 5, 6, 7, 8],
    20: [11, 12, 13, 15, 16, 17, 18, 19],
    21: [9, 10, 11, 13, 14, 15, 16, 17],
    22: [16, 15, 12, 9, 6, 5, 2, 19],
})
address = bus([30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 1, 2, 3, 4, 5], {
    20: [10, 9, 8, 7, 6, 5, 4, 3, 25, 24, 21, 23, 2, 26],
    21: [8, 7, 6, 5, 4, 3, 2, 1, 23, 22, 19],
})
controls = list(map(net, (
    "7.19 7.20 7.21 7.22 7.16 7.6 1.5 8.38 7.26 7.11 7.29 22.11 26.9 "
    "20.20 21.18 8.34 22.1 2.12 2.11 2.9 26.1 26.5 47.2 19.11"
).split()))
pins = [14, 15, 12, 8, 7, 9, 10, 13]
latch = [17, 14, 13, 8, 7, 4, 3, 18]
for i, j in zip(pins, [4, 6, 8, 9, 7, 5, 3, 2]):
    connected(f"32.{i}", f"33.{j}")
for i, j in zip(latch, [16, 14, 12, 11, 13, 15, 17, 18]):
    connected(f"22.{i}", f"33.{j}")

distinct = data + address + controls + [h0, pxl] + [net(f"32.{p}") for p in pins] + [net(f"22.{p}") for p in latch]
if len(set(distinct)) != len(distinct):
    raise ValueError("Short between audio buses, clocks, rails or control signals")

with zipfile.ZipFile(sys.argv[2]) as archive:
    name, = [name for name in archive.namelist() if name.split("/")[-1].lower() == "ag_01.bin"]
    rom = archive.read(name)
if hashlib.sha256(rom).hexdigest() != "9d16f76e984ae82d4625b20c521d93ec436dc4df890ef81b7c024cfad7c070b5":
    raise ValueError("Wrong audio ROM")
pathlib.Path(sys.argv[3]).write_text(rom.hex("\n") + "\n")
