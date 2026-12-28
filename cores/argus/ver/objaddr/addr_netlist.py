import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from video_gates import VideoGates


def emit(path):
    gates = VideoGates(path, prefix="C-")
    kinds = {
        "74LS163A": (28, 40),
        "74x161 / 163 ?": (90, 91),
        "74LS86": (29, 41, 101, 102),
        "74LS08": (3, 52),
        "74LS04": (85,),
        "74LS273": (110,),
        "74LS175": (88,),
        "74LS157": (103, 104),
        "74LS139": (108,),
        "HM6264P-15": (5, 6, 15, 30, 31, 42, 43, 55),
    }
    gates.require_parts(kinds)

    for chip, start, signal in ((40, 0, "x"), (28, 4, "x"), (91, 0, "draw_y"), (90, 4, "draw_y")):
        gates.drive(chip, (14, 13, 12, 11), signal, start)
    gates.drive(110, (12, 15, 16, 19, 2, 5, 6, 9), "read_y")
    for chip, pin, signal in ((88, 15, "row_sel"), (26, 2, "flip")):
        gates.source(gates.net(chip, pin), signal)

    if gates.net(3, 4) != "+5V":
        raise ValueError("Check vertical flip enable on C-IC3.4")
    for chip, a, b, y in ((52, 9, 10, 8), (3, 4, 5, 6)):
        gates.source(gates.net(chip, y), f"{gates.read(chip, a)} & {gates.read(chip, b)}")
    for chip in (29, 41, 101, 102):
        gates.xor86(chip)
    for chip in (103, 104):
        gates.mux157(chip)

    selects = gates.outputs(108, (4, 5, 6, 7))
    code = gates.bus(108, (2, 3))
    enable_n = gates.read(108, 1)
    for channel in range(4):
        gates.body.append(f"assign {selects}[{channel}] = {enable_n} || {code} != 2'd{channel};")

    addr_pins = (10, 9, 8, 7, 6, 5, 4, 3, 25, 24, 21, 23, 2)
    for index, chip in enumerate((5, 6, 15, 30, 31, 42, 43, 55)):
        gates.body.append(f"assign gate_addr[{index}] = {gates.bus(chip, addr_pins)};")
        gates.body.append(f"assign gate_cs_n[{index}] = {gates.read(chip, 20)};")
        if gates.net(chip, 26) != "+5V":
            raise ValueError(f"C-IC{chip}.26: expected CS2 at +5V")
    gates.body.append(f"assign gate_pixel_half = {gates.read(85, 1)};")
    gates.emit()


if __name__ == "__main__":
    emit(sys.argv[1])
