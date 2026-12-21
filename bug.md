# Vivado 2025.2 drops one sprite centering ROM read

Vivado synthesizes different behavior from the SystemVerilog RTL when two
calls to the same function read module-level ROMs with different addresses.
In the reduced example, reversing the calls changes which output breaks.
Passing the ROM data into the function explicitly restores both outputs.
The internal compiler cause is unknown.

## Impact on Game Bub

| Game | Scanner | First call in source | Observed error at normal zoom |
| --- | --- | --- | --- |
| Sunset Riders (053244/053245) | [jt053244_scan.sv](cores/riders/hdl/jt053244_scan.sv) | `hscl` from `hzoom` | Right by half the width |
| Run and Gun (053246/055673) | [jt053246_scan.sv](cores/simson/hdl/jt053246_scan.sv) | `vscl` from `vzoom` | Down by half the height |

Both scanners use `rd_pzoffset` to select a 9-bit scale from a 256×9 ROM
(`zoffset`), a 16×4 ROM (`pzoffset`), or a small constant. At zoom
`0x40`, `zoffset[64]` is 32. For sizes 16, 32, 64 and 128, `zmove`
shifts that value to 8, 16, 32 and 64 respectively. The horizontal path
subtracts this distance from X. The vertical path adds it to the scanline
difference to find the first active row. Losing one distance shifts that
axis by an amount that depends on the individual sprite's size and zoom.
A global alignment adjustment cannot correct a composite character.

Measured first draw coordinates with a common center of (200, 360) in
scanner coordinates, flips off, zoom 64 on both axes, before the fix.

| Size | RTL, both scanners | Synthesized Riders | Synthesized Run and Gun |
| --- | --- | --- | --- |
| 16×16 | (192, 352) | (200, 352) | (192, 360) |
| 32×32 | (184, 344) | (200, 344) | (184, 360) |
| 64×64 | (168, 328) | (200, 328) | (168, 360) |
| 128×128 | (136, 296) | (200, 296) | (136, 360) |

The two scanners call the function in different places. Riders computes
`hscl` every clock and `vscl` from `scan_even` in state 2. Run and Gun
computes `vscl` then `hscl` in one clocked block. The original Riders
build log shows `Synth 8-3886` merging `hscl_reg[2]` through
`hscl_reg[8]` and `Synth 8-3333` propagating zero. The Run and Gun
synthesis checkpoint retains only `vscl_reg[1:0]`. Both designs can
meet timing while computing the wrong coordinates.

## Standalone reproducer

Tested with Vivado 2025.2 Linux x86-64 build 6299465, Artix-7
`xc7a100tcsg324-1`, out-of-context synthesis, and Icarus Verilog 13.0.
No game ROM, board, constraints, or JTFRAME sources are required.
Save the following three files together in a scratch directory.

### repro.sv

The loop generates a representative ROM at elaboration. The game scanners
use literal tables. Only the two clocked reads are needed to see the fault.

```systemverilog
module repro(input logic clk, input logic [9:0] vzoom, hzoom,
             output logic [8:0] vscl, hscl);
    logic [8:0] zoffset [0:255];
    logic [3:0] pzoffset [0:15];
    initial begin
        for (int i = 0; i < 256; i++)
            zoffset[i] = i < 5 ? 511 : (2048 + i/2) / i;
        pzoffset = '{8,7,7,6,6,6,6,5,5,5,5,5,4,4,4,4};
    end

    function [8:0] lookup(input [9:0] zoom);
        case (zoom[9:8])
            0: lookup = zoffset[zoom[7:0]];
            1: lookup = {5'b0,pzoffset[zoom[7:4]]};
            2: lookup = 9'd3;
            3: lookup = 9'd2;
        endcase
    endfunction

    always @(posedge clk) begin
        vscl <= lookup(vzoom);
        hscl <= lookup(hzoom);
    end
endmodule
```

### mini_tb.sv

The first clock edge comes after the UNISIM startup reset. Different input
addresses distinguish a missing read from two identical results.

```systemverilog
`timescale 1ns/1ps
module tb;
    reg clk = 0;
    wire [8:0] vscl, hscl;
    repro dut(clk, 10'd64, 10'd128, vscl, hscl);
    initial begin
        #200 clk = 1;
        #10 $display("vscl=%0d hscl=%0d", vscl, hscl);
        if (vscl !== 32 || hscl !== 16) $fatal(1, "wrong offset");
        $finish;
    end
endmodule
```

### mini.tcl

```tcl
read_verilog -sv repro.sv
synth_design -top repro -mode out_of_context -part xc7a100tcsg324-1
write_verilog -force -mode funcsim netlist.v
```

### Run

Use a shell with Vivado and Icarus on PATH. Set `XILINX_VIVADO` to the
Vivado installation directory. The sed command removes two stray OS
version lines that the Linux container can emit in the netlist header.

```sh
lib="$XILINX_VIVADO/data/verilog/src/unisims"
iverilog -g2012 -o rtl mini_tb.sv repro.sv && vvp rtl
vivado -mode batch -source mini.tcl
sed '/^VERSION_/d' netlist.v > net.v
iverilog -g2012 -y "$lib" -o gates mini_tb.sv net.v && vvp gates
```

| Experiment | RTL (vscl, hscl) | Functional netlist (vscl, hscl) |
| --- | --- | --- |
| As written | (32, 16) | (0, 16) |
| Reverse the two assignment lines | (32, 16) | (32, 0) |
| Explicit ROM arguments below | (32, 16) | (32, 16) |

The failing netlist run exits with `wrong offset`. Vivado reports
`Synth 8-7129` for unused `vzoom[7:0]` in the original example and
ties `vscl[8:2]` low. The low input bits should address the ROM.
The failure already occurs before placement, routing, SDRAM or video scaling.

## Workaround

Replace the function and clocked block in `repro.sv` with the following
and repeat the commands. Only the ROM reads move to the call sites.
The selector, values, and clock latency stay the same.

```systemverilog
    function [8:0] lookup(input [1:0] bank, input [8:0] fine, input [3:0] coarse);
        case (bank)
            0: lookup = fine;
            1: lookup = {5'b0,coarse};
            2: lookup = 9'd3;
            3: lookup = 9'd2;
        endcase
    endfunction

    always @(posedge clk) begin
        vscl <= lookup(vzoom[9:8], zoffset[vzoom[7:0]], pzoffset[vzoom[7:4]]);
        hscl <= lookup(hzoom[9:8], zoffset[hzoom[7:0]], pzoffset[hzoom[7:4]]);
    end
```

In the cores the selector is `zoom[11:8]` for Riders and `zoom[9:8]`
for Run and Gun. Keep the existing per-core constant cases and the original
source of each address. Making the original function `automatic` alone
still left only two bits on the affected axis in both synthesized scanners.

## Scanner regression

The [scanner testbench](modules/jtframe/target/gamebub/ver/sprite_center_tb.sv)
checks the first draw position across 16 width/height combinations and
seven horizontal/vertical zoom pairs. It models the synchronous object
table and scans from one line before the expected top edge until the first
draw or the sprite center. It prints the four normal-zoom coordinates above.
The pre-fix baseline is commit `d1dbc521b77ed13891e7afcf600c4daf8915a9c0`.

Run from the repository root with the same tools as above. Use an empty
`revision` for the working tree or set it to the baseline commit to
reproduce the failures without switching branches.

```bash
revision=
root=$PWD
work=$(mktemp -d)
lib="$XILINX_VIVADO/data/verilog/src/unisims"
tb="$root/modules/jtframe/target/gamebub/ver/sprite_center_tb.sv"
for src in cores/riders/hdl/jt053244_scan.sv cores/simson/hdl/jt053246_scan.sv; do
    top=$(basename "$src" .sv)
    if [ -n "$revision" ]; then
        git show "$revision:$src" > "$work/$top.sv"
    else
        cp "$src" "$work/"
    fi
done
cd "$work"
cat > scan.tcl <<'TCL'
foreach top {jt053244_scan jt053246_scan} {
    create_project -in_memory -part xc7a100tcsg324-1
    read_verilog -sv $top.sv
    synth_design -verilog_define JTFRAME_RELEASE -mode out_of_context -top $top -part xc7a100tcsg324-1
    write_verilog -force -mode funcsim $top.v
    close_project
}
TCL
vivado -mode batch -source scan.tcl
for top in jt053244_scan jt053246_scan; do
    def=
    if [ "$top" = jt053244_scan ]; then def=-DRIDERS; fi
    iverilog -g2012 -DJTFRAME_RELEASE $def -o rtl "$tb" "$top.sv" && vvp rtl
    sed '/^VERSION_/d' "$top.v" > net.v
    iverilog -g2012 $def -y "$lib" -o gates "$tb" net.v && vvp gates
done
```

| Tests passed | Riders | Run and Gun |
| --- | --- | --- |
| Baseline RTL | 112/112 | 112/112 |
| Baseline functional netlist | 0/112 | 0/112 |
| Fixed RTL | 112/112 | 112/112 |
| Fixed functional netlist | 112/112 | 112/112 |

These results cover isolated scanners. Physical Game Bub testing of a new
bitstream is still needed to confirm the effect on gameplay. The separate
screen cropping reports remain outside this test.
