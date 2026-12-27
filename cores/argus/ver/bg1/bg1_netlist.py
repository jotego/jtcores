import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from video_gates import VideoGates


def access(g):
    net, read, bus, source = g.net, g.read, g.bus, g.source
    emit = g.body.append
    g.require_parts({
        "74LS74A": (84,), "74LS08": (106,), "74LS138": (138,), "74LS86": (141,),
        "74LS157": (124, 125, 126), "74LS32": (155,),
    })
    assert net(141, 2) == net(141, 10) == net(141, 13) == net(83, 6)
    assert net(107, 12) == net(109, 9) == net(72, 9)
    assert net(107, 13) == net(138, 15)
    assert net(107, 9) == net(84, 3)
    assert net(72, 8) == net(84, 11)
    assert net(72, 4) == net(84, 13) == net(106, 4)
    assert net(84, 8) == net(112, 19) == net(125, 1) == net(126, 1)
    assert net(84, 8) == net(124, 1) == net(155, 2) == net(106, 5)
    assert net(84, 5) == net(16, 12)
    assert net(72, 3) == g.nets["C-J1", 41]
    assert net(155, 1) == g.nets["C-IC95", 17]
    source(net(141, 2), "map_pol")
    g.xor86(141, (3, 8, 11))
    decoder = g.outputs(138, (15, 14, 13, 12, 11, 10, 9, 7))
    emit(f"jt74138 u138(.e1_b({read(138, 4)}), .e2_b({read(138, 5)}), .e3({read(138, 6)}), "
         f".a({bus(138, (1, 2, 3))}), .y_b({decoder}), .VDD(1'b1), .VSS(1'b0));")
    source(net(107, 9), "map_clk")
    emit("wire [5:0] scan_phases;")
    emit(f"jt74174 u107(.clk({read(107, 9)}), .d({{1'b0, {read(107, 13)}, 4'b0}}), "
         f".q(scan_phases), .cl_b({read(107, 1)}), .VDD(1'b1), .VSS(1'b0));")
    source(net(107, 12), "access_mode ? scan_phases[4] : (clk && color_cen)")
    source(net(72, 3), "tile_sel_n")
    source(net(72, 4), f"~{read(72, 3)}")
    source(net(72, 8), f"~{read(72, 9)}")
    source(net(106, 6), f"{read(106, 4)} & {read(106, 5)}")
    hold = g.outputs(84, (5, 8))
    emit(f"jt7474 u84(.d1({read(84, 2)}), .pr1_b({read(84, 4)}), .cl1_b({read(84, 1)}), "
         f".clk1({read(84, 3)}), .q1({hold}[0]), .q1_b(), .d2({read(84, 12)}), "
         f".pr2_b({read(84, 10)}), .cl2_b({read(84, 13)}), .clk2({read(84, 11)}), "
         f".q2(), .q2_b({hold}[1]), .VDD(1'b1), .VSS(1'b0));")
    source(net(155, 1), "wr_n")
    source(net(155, 3), f"{read(155, 1)} | {read(155, 2)}")
    g.mux157(124, (4,))
    emit(f"wire gate_hold = {read(16, 12)};")
    emit(f"wire gate_oe_n = {read(112, 19)};")
    emit(f"wire gate_we_n = {read(127, 21)};")


def generate(path):
    g = VideoGates(path, timing=True)
    net, read, bus, source, outputs = g.net, g.read, g.bus, g.source, g.outputs
    emit = g.body.append

    drive = g.drive

    g.require_parts({
        "74LS04": (72,), "74LS74A": (71, 97), "74LS86": (98, 108),
        "74LS139": (65,), "74LS138": (87,), "74LS174": (107, 109), "74LS245": (112,),
        "74LS257A": (85,), "74LS273": (86, 110, 111, 143),
        "74LS374": (82,), "27256": (99,), "HY2116-10": (127,),
    })

    assert net(65, 1) == g.nets["C-IC37", 12]
    assert net(65, 5) == net(87, 5)
    assert net(87, 4) == g.nets["C-IC95", 17] and net(87, 6) == "+5V"
    assert net(87, 11) == net(71, 11)
    for bit, (ic, pin) in enumerate(((87, 1), (87, 2), (87, 3), (65, 2), (65, 3))):
        assert net(ic, pin) == f"/BA{bit}"

    for ic, pin, signal in ((107, 7, "ram_cen"), (107, 10, "load_cen"),
                            (72, 6, "byte_cen"), (87, 11, "enable_cen")):
        source(net(ic, pin), f"(clk && {signal})")

    access(g)
    assert net(127, 18) == net(127, 20) == "GND"
    for i, p in enumerate((9, 10, 11, 13, 14, 15, 16, 17)):
        assert net(112, 9-i) == f"/BD{i}"
        assert net(112, 11+i) == net(127, p)
    drive(127, (9, 10, 11, 13, 14, 15, 16, 17), "ram_data")

    g.latch(111, range(8))
    g.latch(110, range(8))
    assert net(109, 14) != net(111, 5)
    assert net(84, 3) == net(105, 11)
    g.latch(109, range(5))
    assert net(97, 3) == net(97, 11) == net(110, 11)
    assert all(net(97, p) == "+5V" for p in (1, 4, 10, 13))
    flips = outputs(97, (5, 9, 8))
    emit(f"jt7474 u97(.d1({read(97, 2)}), .pr1_b(1'b1), .cl1_b(1'b1), "
         f".clk1({read(97, 3)}), .q1({flips}[0]), .q1_b(), .d2({read(97, 12)}), "
         f".pr2_b(1'b1), .cl2_b(1'b1), .clk2({read(97, 11)}), "
         f".q2({flips}[1]), .q2_b({flips}[2]), .VDD(1'b1), .VSS(1'b0));")

    drive(143, (16, 2, 19, 5), "scan_x")
    drive(54, (4, 1, 13, 10), "scan_y")
    g.xor86(98)
    g.xor86(108)

    assert net(99, 20) == net(99, 22) == "GND"
    assert net(99, 1) == "+5V"
    addr = bus(99, (10, 9, 8, 7, 6, 5, 4, 3, 25, 24, 21, 23, 2, 26, 27))
    emit(f"wire [14:0] gate_rom_addr = {addr};")
    drive(99, (11, 12, 13, 15, 16, 17, 18, 19), "rom_data")
    g.latch(86, range(8))

    assert net(71, 10) == net(71, 13) == "+5V"
    assert net(71, 12) == net(112, 9)
    source(net(112, 9), "enable_data")
    disable = outputs(71, (8,))
    emit(f"jt7474 u71(.d1(1'b0), .pr1_b(1'b1), .cl1_b(1'b1), .clk1(1'b0), "
         f".q1(), .q1_b(), .d2({read(71, 12)}), .pr2_b(1'b1), .cl2_b(1'b1), "
         f".clk2({read(71, 11)}), .q2(), .q2_b({disable}[0]), .VDD(1'b1), .VSS(1'b0));")
    mux = outputs(85, (4, 7, 9, 12))
    emit(f"jt74257 u85(.sel({read(85, 1)}), .en_b({read(85, 15)}), "
         f".a({bus(85, (2, 5, 11, 14))}), .b({bus(85, (3, 6, 10, 13))}), "
         f".y({mux}), .VDD(1'b1), .VSS(1'b0));")

    emit(f"wire [7:0] gate_tile_addr = {g.palette_inputs(82)};")
    emit(f"wire gate_tile_valid = ~{read(85, 15)};")
    g.emit()


if __name__ == "__main__":
    generate(sys.argv[1])
