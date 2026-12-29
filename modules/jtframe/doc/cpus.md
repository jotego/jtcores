# CPUs

Some CPUs are included in JTFRAME. Some of them can be found in other repositories in Github but the versions in JTFRAME include clock enable inputs and other improvements.

CPUs should have their respective license file in the folder, or directly embedded in the files. Note that they don't use GPL3 but more permissive licenses.

Many CPUs have convenient wrappers that add cycle recovery functionality, or
that allow the selection between different modules for the same CPU.

CPU selection is done via verilog [macros](macros.md).

Resource utilization is based on MiST (Cyclone III) unless marked otherwise.
EP4CE22 rows use the Cyclone IV E EP4CE22F17C6 with Quartus 20.1.
The [Yosys rows](../../jt680x/README.md#resource-usage) count Cyclone IV E
4-input LUTs before packing, with microcode synthesized as logic.

Processor    | Logic Cells | BRAM | Remarks
-------------|------------:|-----:|-------------------------------------------------------------------------
M68000       |        5171 |    6 | fx68k
i8751        |        4019 |    5 | jtframe_8751mcu (Oregano version)
i8751        |        2631 |    5 | jtframe_8751mcu (jt8051 version)
M6809        |        2992 |    0 | mc6809i
Konami CPU   |        2521 |    2 | JTKCPU
Z80          |        2476 |    2 | jtframe_sysz80 (T80s)
MC6802       |        1823 |    0 | jt6802, 212 flip-flops (Yosys 0.72)
NSC8105      |        1942 |    0 | jtnsc8105, 212 flip-flops (Yosys 0.72)
jt680x       |        1556 |    0 | 6801 variant (ucode synthesized as logic)
jt680x       |         516 |   19 | 6801 variant (ucode synthesized as BRAM)
6801_core.sv |        1039 |    0 | 3rd party 6801 core
6502         |         832 |    0 | T65 (VHDL)
6502         |         937 |    0 | chip_6502 (Andrew Holme)
PicoBlaze    |         950 |    0 | PauloBlaze
MCS48        |         657 |    3 | T48 (VHDL)
Z8002        |        4021 |    8 | jtz8000 (EP4CE22, Quartus 20.1)
Z8002 x2     |        8038 |    8 | jtz8000_dual, two CPUs sharing one microcode ROM (EP4CE22, Quartus 20.1)

## M68000

fx68k is the preferred module. Because it designed in System Verilog, it cannot be simulated with Verilator. JTCORES points to a fork that contains a version manually converted to Verilog.

A [tool](https://github.com/ijor/fx68k/issues/16) capable of making the conversion from System Verilog to Verilog automatically appeared later. It has not been tested in JTCORES yet.

## Z80

The two basic modules to instantiate are:

- jtframe_sysz80_nvram
- jtframe_sysz80

These two modules offer a Z80 CPU plus:

- A connected RAM (or NVRAM)
- Automatic interrupt clear if CLR_INT parameter is set
- Automatic wait cycles inserted on M1 falling edge if M1_WAIT is set larger than zero

## Z8000

jtz8000 is a microcoded Zilog Z8002 (non-segmented Z8000) generated with
`jtframe ucode`. Use `jtz8000` for one CPU, or `jtz8000_dual` for two CPUs that
share one microcode ROM. Its `cen` input gives four microcode steps per CPU
clock, with at least one idle clock between enables. The latency wrapper
replays the steps lost while memory is late only if `cen` runs at clk/4 or
slower. See [modules/jtz8000/README.md](../../jtz8000/README.md) for the ports,
the bus timing and the resource details on Cyclone IV E and Cyclone V.

## 6502

There are two versions of the 6502 in JTFRAME:

- the T65, a re-implementation in VHDL
- the chip6502, a 1:1 translation of the original netlist by [Andrew Holme](http://www.aholme.co.uk/6502/Main.htm)

The netlist to verilog conversion requires a clock at least 16x faster than the target 6502 speed, and a 50% duty cycle for a PHI signal that represents the actual 6502 clock. The output has glitches similar to the original ones (not necessarily at the same time). Because of this, the connection is not straight forward. The wrapper [jtframe_mos6502](../hdl/cpu/jtframe_mos6502.v) takes care of these things. However, trying to use the ready signal so the CPU waits for memory data does not seem to operate reliably.

Because of the issue with the ready signal, the recommended CPU core is the T65 one. T65 also has a smaller footprint.

## 65C02

This CPU is different from the 6502: it has more instructions. The T65 module does not implement it correctly, failing for op codes such as $1A = INC A, or $B2 = LDA ($dir)

## VHDL

Verilator cannot simulate VHDL. It is possible to run mixed language simulations in _jtframe_ by using _modelsim_ in the simulation with `jtsim -modelsim`. However, this is very slow. In order to speed it up, convert the modules to verilog first using [ghdl](https://github.com/ghdl).

Note that `@` must go before the file name. As usual, file list order for VHDL is important.

```
ghdl -a -fsynopsys @gatherfile
ghdl synth --out=verilog toplevel_name > toplevel_name.v
```

To use `ghdl` in Ubuntu declare this function:

```
ghdl ()
{
    docker run -ti -w/mnt -v `pwd`:/mnt ghdl/ghdl:ubuntu22-llvm-11 ghdl $*
}
```

When converting VHDL to Verilog, it might be needed to rename instance names because they are used by the tool to generate signal names and that can create duplications in the verilog code. See [this issue](https://github.com/ghdl/ghdl/issues/2329).

Another valid tool is [VHD2VL](https://github.com/ldoolitt/vhd2vl)
