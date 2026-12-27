import xml.etree.ElementTree as ET

q8 = (2, 5, 6, 9, 12, 15, 16, 19)
d8 = (3, 4, 7, 8, 13, 14, 17, 18)
q6 = (2, 5, 7, 10, 12, 15)
d6 = (3, 4, 6, 11, 13, 14)


class VideoGates:
    def __init__(self, path, timing=False, prefix="V-"):
        self.prefix = prefix
        xml = ET.parse(path)
        self.parts = {p.get("ref"): p.findtext("value") for p in xml.findall("components/comp")}
        self.nets = {}
        for net in xml.findall("nets/net"):
            for node in net.findall("node"):
                if not node.get("pin").isdigit():
                    continue
                key = node.get("ref"), int(node.get("pin"))
                if key in self.nets:
                    raise ValueError(f"Duplicated terminal {key}")
                self.nets[key] = net.get("name")
        self.sources = {}
        self.loads = {}
        self.body = []
        self.timing = timing

    def require_parts(self, groups):
        for kind, chips in groups.items():
            for chip in chips:
                name = f"{self.prefix}IC{chip}"
                found = self.parts[name]
                if found != kind:
                    raise ValueError(f"{name}: expected {kind}, found {found}")

    def net(self, chip, pin):
        ref = f"IC{chip}" if isinstance(chip, int) else chip
        return self.nets[self.prefix + ref, pin]

    def source(self, key, signal):
        if key in self.sources or key in ("+5V", "GND"):
            raise ValueError(f"Multiple drivers on {key}")
        self.sources[key] = signal

    def drive(self, chip, pins, signal, start=0):
        for i, p in enumerate(pins, start):
            self.source(self.net(chip, p), f"{signal}[{i}]")

    def xor86(self, chip, used=(3, 6, 8, 11)):
        for a, b, y in ((1, 2, 3), (4, 5, 6), (9, 10, 8), (12, 13, 11)):
            if y in used:
                self.source(self.net(chip, y), f"{self.read(chip, a)} ^ {self.read(chip, b)}")

    def mux157(self, chip, used=(4, 7, 9, 12)):
        sel, enable_n = self.read(chip, 1), self.read(chip, 15)
        for a, b, y in ((2, 3, 4), (5, 6, 7), (11, 10, 9), (14, 13, 12)):
            if y in used:
                signal = f"!{enable_n} && ({sel} ? {self.read(chip, b)} : {self.read(chip, a)})"
                self.source(self.net(chip, y), signal)

    def palette_inputs(self, chip):
        low = [self.net(80, p) for p in range(8, 0, -1)]
        if len(set(low)) != 8 or any(self.net(80, p) != self.net(94, p) for p in (*range(1, 9), 22, 23)):
            raise ValueError("Check palette bus")
        if self.net(80, 19) != "GND" or self.net(94, 19) != "GND":
            raise ValueError("Check palette RAM A10")
        pairs = zip(q8, d8) if chip != 96 else ((20-p, p) for p in range(2, 10))
        order = {self.net(chip, q): d for q, d in pairs}
        return self.bus(chip, [order[k] for k in low])

    def read(self, chip, pin):
        key = self.net(chip, pin)
        if key in ("+5V", "GND"):
            return "1'b1" if key == "+5V" else "1'b0"
        return self.loads.setdefault(key, f"n_{len(self.loads)}")

    def bus(self, chip, pins):
        return "{" + ", ".join(self.read(chip, p) for p in reversed(pins)) + "}"

    def outputs(self, chip, pins):
        name = f"ic{chip}"
        self.body.append(f"wire [{len(pins)-1}:0] {name};")
        for i, p in enumerate(pins):
            self.source(self.net(chip, p), f"{name}[{i}]")
        return name

    def latch(self, chip, used, check_clear=True):
        kind = self.parts[f"{self.prefix}IC{chip}"]
        if kind not in ("74LS273", "74LS174"):
            raise ValueError(f"Unexpected IC{chip}: {kind}")
        wide = kind == "74LS273"
        dp, qp, cp = (d8, q8, 11) if wide else (d6, q6, 9)
        data = [self.read(chip, p) if i in used else "1'b0" for i, p in enumerate(dp)]
        q = self.outputs(chip, qp)
        out = q
        if wide and self.timing:
            out = f"{q}_raw"
            self.body.append(f"wire [7:0] {out}; assign #20 {q} = {out};")
        if check_clear and self.net(chip, 1) != "+5V":
            raise ValueError(f"Check IC{chip} clear")
        self.body.append(
            f"jt74{273 if wide else 174} u{chip}(.clk({self.read(chip, cp)}), "
            f".d({{{', '.join(reversed(data))}}}), .q({out}), .cl_b(1'b1), .VDD(1'b1), .VSS(1'b0));"
        )

    def emit(self):
        missing = self.loads.keys() - self.sources.keys()
        if missing:
            raise ValueError(f"Missing sources: {sorted(missing)}")
        for signal in self.loads.values():
            print(f"wire {signal};")
        print("\n".join(self.body))
        for key, signal in self.loads.items():
            print(f"assign {signal} = {self.sources[key]};")


def read_rom(archive, name, size, crc):
    entry, = [e for e in archive.infolist() if e.filename.split("/")[-1] == name]
    if entry.file_size != size or entry.CRC != crc:
        raise ValueError(f"Unexpected reference image: {name}")
    return archive.read(entry)


if __name__ == "__main__":
    import sys
    import zipfile
    _, path, name, size, crc = sys.argv
    with zipfile.ZipFile(path) as archive:
        print(read_rom(archive, name, int(size), int(crc, 16)).hex("\n", 1))
