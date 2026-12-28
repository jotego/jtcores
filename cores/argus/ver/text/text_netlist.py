import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from video_gates import VideoGates


def memory(g):
    net, read, bus, source = g.net, g.read, g.bus, g.source
    if net(59, 18) != "GND" or net(59, 20) != "GND":
        raise ValueError("Check IC59 enables")
    source(net(148, 12), "h[3]")
    g.drive(147, (14, 13, 12), "h", 5)
    g.drive(146, (12, 11), "v", 3)
    source(net(145, 14), "v[5]")
    source(net(62, 6), "ly6")
    source(net(145, 12), "v[7]")
    source(net(4, 4), "ds5")
    source(net(4, 6), f"{read(4, 4)} & {read(4, 5)}")
    source(net(16, 6), f"{read(16, 4)} | {read(16, 5)}")
    source(net(78, 4), f"~{read(78, 3)}")
    source(g.nets["C-IC95", 17], "wr_n")
    source(net(16, 2), "inhibit")
    source(net(16, 3), f"{read(16, 1)} | {read(16, 2)}")
    g.xor86(45, (3, 6, 8))
    g.xor86(46, (6, 8, 11))
    g.xor86(61)
    for ic in (43, 44, 60):
        g.mux157(ic)
    addr = bus(59, (8, 7, 6, 5, 4, 3, 2, 1, 23, 22, 19))
    g.body.append(f"wire [10:0] gate_ram_addr = {addr};")
    g.body.append(f"wire gate_we_n = {read(59, 21)};")


def generate(path):
    g = VideoGates(path, timing=True)
    net, read, bus, source, outputs = g.net, g.read, g.bus, g.source, g.outputs
    emit = g.body.append

    def check(condition, name):
        if not condition:
            raise ValueError(f"Check {name}")

    drive = g.drive

    g.require_parts({
        "74LS245": (42, 96), "74LS138": (31,), "74LS175": (32,), "74LS86": (14, 15, 45, 46, 61),
        "74LS157": (2, 43, 44, 60, 95),
        "74LS20": (66,), "74LS04": (78, 131), "74LS08": (4, 76), "74LS32": (16, 77),
        "74LS74A": (64,), "74LS139": (65,), "74LS374": (69, 81, 82),
    })

    check(net(78, 5) == net(128, 5), "H0")
    check(net(16, 2) == net(42, 19) == net(3, 6) == net(4, 9), "text bus enable")
    check(net(3, 1) == net(4, 10) == net(52, 8), "bus clear")
    check(net(106, 6) == net(84, 1), "tile clear")
    check(net(78, 3) == net(31, 3) == net(148, 13), "text H2 select")
    check(net(4, 4) == net(16, 4) == net(83, 2), "text flip input")
    check(net(4, 5) == "+5V" and net(16, 5) == "GND", "text flip polarity")
    check(net(4, 6) == net(45, 2), "text address flip")
    check(net(4, 12) == net(128, 9) and net(4, 13) == "+5V", "pixel clock")
    check(net(16, 12) == net(84, 5) and net(16, 13) == net(3, 9), "CPU clock masks")
    check(net(16, 11) == net(16, 10) and net(16, 8) == g.nets["C-IC46", 14], "CPU clock output")
    check(net(3, 10) == net(3, 12) == net(84, 2) == net(84, 4) == "+5V", "CPU mask presets")
    memory(g)
    source(net(148, 14), "h[1]")
    source(net(148, 13), "h[2]")
    dec = outputs(31, (15, 14, 13, 12, 11, 10, 9, 7))
    emit(f"jt74138 u31(.e1_b({read(31, 4)}), .e2_b({read(31, 5)}), .e3({read(31, 6)}), "
         f".a({bus(31, (1, 2, 3))}), .y_b({dec}), .VDD(1'b1), .VSS(1'b0));")
    source(net(4, 3), f"{read(4, 1)} & {read(4, 2)}")
    check(net(32, 5) == net(31, 15), "Y0")
    check(net(32, 6) == net(3, 3), "text grant clock")
    check(net(32, 12) == net(31, 7), "Y7")
    check(net(32, 11) == net(27, 11) == net(29, 9), "TX_CK")
    check(net(3, 11) == net(4, 11) == net(32, 9) == net(16, 9), "FF_CLK")
    source(net(128, 9), "clk")
    source(net(4, 11), f"{read(4, 12)} & {read(4, 13)}")
    emit("wire [3:0] phase_n;")
    emit(f"jt74175 u32(.d({{{read(32, 13)}, {read(32, 12)}, {read(32, 5)}, {read(32, 4)}}}), "
         f".q(), .qn(phase_n), .cl_b({read(32, 1)}), .clk({read(32, 9)}), .VDD(1'b1), .VSS(1'b0));")
    for pin, name, bit in [(3, "code", 0), (11, "attr", 2), (14, "color", 3)]:
        source(net(32, pin), f"scan_clocks ? phase_n[{bit}] : (clk && {name}_cen)")
    source(net(148, 11), "addr_test ? h[4] : (clk && row_cen)")
    for ic, pin, name in [(78, 6, "byte"), (122, 8, "pxl")]:
        source(net(ic, pin), f"(clk && {name}_cen)")

    drive(158, (8, 7, 4, 3, 18, 17, 14, 13), "ram_data")
    check({net(42, p) for p in range(11, 19)} ==
          {net(59, p) for p in (9, 10, 11, 13, 14, 15, 16, 17)}, "text RAM")
    for p in range(2, 10):
        source(net(42, 20-p), read(42, p))
    g.latch(26, range(8))
    g.latch(27, range(8))
    check(net(29, 13) == net(26, 7) != net(30, 13), "TX2")
    check(net(29, 2) == net(45, 12), "IC29 Q0 to IC45")
    check(net(29, 3) == net(26, 17) == net(59, 14) == net(42, 16), "TX6 to IC29 D0")
    g.latch(29, (0, 3, 4, 5))
    emit(f"wire [2:0] gate_attr = {bus(29, (15, 10, 12))};")
    drive(62, (14, 4, 3), "scan_y")
    g.latch(30, (1, 2, 3))
    g.latch(28, (0, 2, 3, 4, 5))
    emit(f"wire [4:0] gate_latched = {bus(28, (2, 15, 10, 7, 12))};")
    check(net(14, 13) == net(148, 13), "H2")
    check(net(46, 2) == net(29, 15) and net(15, 5) == net(46, 3), "text Y reversal")
    g.xor86(45, (11,))
    g.xor86(46, (3,))
    check(net(14, 2) == net(16, 6), "text nibble reversal")
    source(net(128, 5), "h0")
    g.xor86(14)
    g.xor86(15, (6, 8, 11))
    check(net("ROM14", 27) == "+5V" and net("ROM14", 20) == net("ROM14", 22) == "GND", "ROM14")
    check(net(2, 6) == net(1, 15), "text low nibble D3")
    check(net("ROM14", 3) == net(27, 15), "ROM14 A7")
    check(net(14, 9) == net(148, 14) != net(14, 11), "H1")
    addr = bus("ROM14", (10, 9, 8, 7, 6, 5, 4, 3, 25, 24, 21, 23, 2, 26))
    emit(f"wire [13:0] gate_rom = {addr};")
    drive("ROM14", (11, 12, 13, 15, 16, 17, 18, 19), "rom_data")
    g.latch(1, range(8))
    mux = outputs(2, (4, 7, 9, 12))
    emit(f"jt74157 u2(.S({read(2, 1)}), .Gn({read(2, 15)}), .A({bus(2, (2, 5, 11, 14))}), "
         f".B({bus(2, (3, 6, 10, 13))}), .Y({mux}), .VDD(1'b1), .VSS(1'b0));")
    g.latch(68, range(8))

    priority(g)
    g.emit()


def priority(g):
    net, read, bus, source, outputs = g.net, g.read, g.bus, g.source, g.outputs
    emit, drive = g.body.append, g.drive
    drive(34, (9, 12, 7, 4), "map_addr")
    drive(49, (7, 5, 2, 15), "map_addr", 4)
    drive(85, (12, 4, 7, 9), "tile_addr")
    drive(109, (10, 7, 12, 5), "tile_addr", 4)
    for y, pins, driver, src_pins in (
        (6, (1, 2, 4, 5), 68, (19, 16, 15, 12)),
        (8, (9, 10, 12, 13), 85, (9, 7, 4, 12)),
    ):
        for pin, out in zip(pins, src_pins):
            if net(66, pin) != net(driver, out):
                raise ValueError(f"Check IC{driver}.{out} to IC66.{pin}")
        source(net(66, y), f"~&{bus(66, pins)}")
    source(net(78, 2), f"~{read(78, 1)}")
    source(net(76, 3), f"{read(76, 1)} & {read(76, 2)}")
    source(net(77, 3), f"{read(77, 1)} | {read(77, 2)}")
    source(net(77, 11), f"{read(77, 12)} | {read(77, 13)}")
    bank = outputs(64, (9, 5))
    emit(f"jt7474 u64(.d1({read(64, 2)}), .pr1_b({read(64, 4)}), .cl1_b({read(64, 1)}), "
         f".clk1({read(64, 3)}), .q1({bank}[1]), .q1_b(), .d2({read(64, 12)}), "
         f".pr2_b({read(64, 10)}), .cl2_b({read(64, 13)}), .clk2({read(64, 11)}), "
         f".q2({bank}[0]), .q2_b(), .VDD(1'b1), .VSS(1'b0));")
    source(g.nets["C-IC59", 3], "~cpu_cs")
    source(net(131, 10), f"~{read(131, 11)}")
    enables = outputs(65, (12, 11, 10, 9))
    emit(f"jt74139 u65(.en1_b(1'b1), .a1(2'd0), .y1_b(), .en2_b({read(65, 15)}), "
         f".a2({bus(65, (14, 13))}), .y2_b({enables}));")
    for i, p in enumerate(range(18, 10, -1)):
        source(g.nets["C-IC93", p], f"cpu_addr[{i}]")
    for i, p in enumerate((16, 15), 8):
        source(g.nets["C-IC95", p], f"cpu_addr[{i}]")
    source(g.nets["C-IC95", 14], "ba[10]")
    if net(96, 1) != "+5V" or net(95, 15) != "GND":
        raise ValueError("Check CPU palette access")
    g.mux157(95, (7, 9))
    for ic in (69, 82, 81, 96):
        data = g.palette_inputs(ic)
        if ic == 96:
            emit(f"wire [7:0] pa96 = {data};")
        else:
            emit(f"reg [7:0] pa{ic}; always @(posedge {read(ic, 11)}) pa{ic} <= {data};")
        if ic == 81:
            emit(f"wire [7:0] gate_text = {data};")
    emit(f"wire [3:0] gate_drivers = ~{{{read(96, 19)}, {read(81, 1)}, {read(82, 1)}, {read(69, 1)}}};")
    emit("wire [7:0] gate_pa = gate_drivers[3] ? pa96 : gate_drivers[2] ? pa81 : gate_drivers[1] ? pa82 : pa69;")
    emit(f"wire [9:0] gate_pal = {{{read(80, 22)}, {read(80, 23)}, gate_pa}};")


if __name__ == "__main__":
    generate(sys.argv[1])
