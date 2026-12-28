# IOCTL Indexes

For I/O (SDRAM download, etc.) the following indexes are used

| Purpose              | MiST | MiSTer | Pocket          | Sim File  |
|:---------------------|:-----|:-------|:----------------|:----------|
| Main ROM             | 0    | 0      | 1               | rom.bin   |
| JTFRAME options      | 1    | 1      | F900'0000 write | core.mod  |
| Cartridges           |      | 4      | 4               | cart.bin  |
| NVRAM                | 255  | 2      | 2               | nvram.bin |
| Cheat ROM            | 16   | 16     | 16              |           |
| Beta keys            | N/A  | 17     | 17              |           |
| CRT-VGA/SNAC Config  | N/A  | N/A    | 18              |           |
| DIP switches         | N/A  | 254    | N/A             |           |
| Cheat switches       | N/A  | 255    | N/A             |           |

The cheat ROM and the beta key files must be stored in the folder `/Assets/jtpatreon/common`

`beta.bin` holds 32 random bytes, made by `jtbeta`. The core compares only the
first four with **JTFRAME_UNLOCKKEY**. The rest keep the checksums listed in the
MRA and Pocket JSON files from giving the key away. `jtframe` still takes the old
4-byte files, with a warning.

In order to use cartridges:

- Define **JTFRAME_CART_OFFSET** in *macros.def*
- Define **carts** in the **[ROM]** section of *mame2mra.toml*

In MiSTer, the IOCTL ID for cartridges is limited to 6 bits. That enforces a 6-bit limit at JTFRAME for all indexes. But, MiSTer reserves some indexes for which 8 bits are used. See the table above.

## core_mod (JTFRAME options)

Bit    |  Use                      | Set by
-------|---------------------------|---------
0      | High for vertical games   | mame.xml
1      | Lightgun game             | mame.xml
2      | XOR with dip_flip         | mame.xml
3      | Vertical frame bit 0      | mame.xml
4      | V. frame bit 1            | mame.xml
5      | Horizontal frame bit 0    | mame.xml
6      | H. frame bit 1            | mame.xml
7      | One-player light gun*     | mame.xml
15-8   | sound volume              | mame2mra.toml's audio section
16     | dial input enable         | mame2mra.toml's buttons section
17     | reverse the dial          | mame2mra.toml's buttons section

* Bits 7 and above are not supported by MiST-family ARC loading. See
[inputs.md](inputs.md#one-player-light-gun-games) for bit 7.

If JTFRAME_VERTICAL is defined, bit 0 is set during power up. The contents of core_mod can be set by defining a index=1 rom in the MRA file.

H/V Frame | Meaning
----------|---------
00        | No frame
01        | 8-pixel or 8-line frame
10        | Reserved
11        | 16-pixel or 16-line frame

The volume is defined in the TOML file **Audio** section like this:

``` TOML
[Audio]
volume = [
    { machine="secretag", value=0x70 },
    { machine="bouldash", value=0x34 },
]
```

A value of 0x80 means unity gain. Valid values range from 0x10 to 0xFF. If there is no **Audio** section, the framework will set the game to unity gain. Volume setting is not supported in the MiST family because of limitations in the *core_mod* assignment to just 7 bits.

## Cartridges

If a system has a BIOS (firmware) plus cartridge ROMs, like NeoGeo Pocket, then there will be two different ROM transfers. The first one has the BIOS and is considered the *main ROM*. The second one contains the cartridge dump, i.e. the real game. The cartridge uses a different download index.

The core logic does not have access to the download index as that is *target* specific. Instead, the core should define the **JTFRAME_CART_OFFSET** as the download address start for cartridge data. JTFRAME will add that offset to **ioctl_addr** when sending data to the core.

**JTFRAME_CART_OFFSET** can be matched with **JTFRAME_BA1_START** so data is automatically sent to bank 1, for instance.

Declaring **JTFRAME_CART_OFFSET** will also enable the load option for the cartridge index in the MiSTer OSD menu. See [MiSTer's config string](../target/mister/cfgstr) and [MiSTer's documentation](https://github.com/MiSTer-devel/Wiki_MiSTer/wiki/Core-configuration-string).

There are two files linking what to be loaded during simulation:

- rom.bin is either the ROM data from MRA files or the firmware
- cart.bin is the cartridge data for systems using firmware and cartridges

If there is firmware, this is transferred first in simulation.

## Saving Data to the SD Card

It is possible to save information on the SD card. You have to follow these steps:

1. Define the macro **JTFRAME_IOCTL_RD** with the size of the dump
2. Define the **ioctl_ram** input signal and the 8-bit **ioctl_din** output bus as ports in the game module
3. If you use *mame2mra.toml*, simply regenerate the files with `jtframe mra <corename>`. If not, manually add a `<nvram index="2" size="your data size"/>` element to the MRA.

When **ioctl_ram** is high, JTFRAME expects **ioctl_din** to have the contents matching the address at **ioctl_addr**. There is no read strobe and read speed is controlled by the platform firmware, so it may be too fast for direct dumping off the SDRAM. Note that **ioctl_ram** is also high when the firmware is sending the NVRAM data to the core during the downloading phase. You can distinguish between the two scenarios by checking the **downloading** signal.

If **ioctl_ram** comes from SDRAM, then care must be taken to toggle the sdram slot **cs** signal, as the *ram request* modules require **cs** to toggle to read new data.

The write operation is triggered from the OSD *save settings* (MiSTer) or *Save NVRAM* (MiST) option. PocketFPGA support is not ready yet.

### Automatic SDRAM Dump

A fraction of bank zero's SDRAM contents can be dumped to the micro SD card on **MiSTer** using the NVRAM interface. The underlying implementation consists of using BRAM to make a *shadow* copy of the SDRAM contents. Because BRAM is scarce in most FPGA devices, this approach is only valid for MiSTer.

You have to define two macros in macros.def:

```
JTFRAME_SHADOW=0x10_0000
JTFRAME_SHADOW_LEN=10
```

The first one defines the start address, and the second the number of address bits to dump. The example above will dump 1k-word, i.e. 2kByte.

The MRA file must include `<nvram index="2" size="2048"/>`. MiSTer will create a dump file each time the `save settings` option is selected in the OSD.

At the time of writing, MiSTer firmware does not correctly handle NVRAM sizes equal to or above 64kB.

# Memory RTL Generator

JTFRAME expects the core game module to have the SDRAM interface ports for downloading the game data and accessing the SDRAM during the core operation. The interface supports full access to the four SDRAM banks. JTFRAME also provides the developer with a series of modules to interface with the SDRAM as easily as possible.

However, making these connections is error prone and also ties the core to a SDRAM memory implementation. Taking the SDRAM out of the game module will make it implementation independent. A game module that just demands data and waits for it can then be connected to a SDRAM, BRAM, DDR or other technology. The problem with this approach is how to make a meaningful data interface for the core.

Another problem with instantiating all the memory modules is simply the verbosity required to do it. Declaring signals, instantiating the right cells, etc. is easy yet error prone.

In order to tackle these two problems, it is possible to create a YAML file called *mem.yaml* in the core's *hdl* folder. JTFRAME will compile a memory interface based on this file. The game module interface must match the one defined in the *mem.yaml*. This is an example from the [kicker](https://github.com/jotego/jtkicker) core:

```
sdram:
  preaddr: true
  banks:
    -
      buses:
        -
          name: scr
          # 32-bit buses are indexed like
          # scr_addr[13:1], the LSB (index 0)
          # is always zero
          addr_width: 14
          data_width: 32
          offset: "`SCR_START >> 1"
        -
          name: objrom
          addr_width: 15
          data_width: 32
          offset: "`OBJ_START >> 1"
          # rw: true/false
        -
          name: pcm
          addr_width: 16
          data_width: 8
          offset: "`PCM_START >> 1"
        -
          name: main
          addr_width: 16
          data_width: 8
```

In this example only one bank is used. You can check the *game_sdram.v* file that is generated to see what JTFRAME does. Another core that uses *mem.yaml* is [Extermination](https://github.com/jotego/jtbubl). Eventually, all cores should take this approach. Explicit SDRAM modules are deprecated for new cores.

*mem.yaml* can also instantiate BRAM modules, making it easy to swap a given memory location from SDRAM to BRAM. BRAM modules are also easily configurable for saving back to the SD card via the IOCTL interface. For example:

```
bram:
  - name: eerom
    addr_width: 11
    data_width: 8
    din: mcu_dout
    rw: true
    ioctl: { save: true, order: 0 }
```

This will generate the right code for the BRAM instantiation with dumping through IOCTL and an auxiliary *dump2bin.sh* in the *ver/game* folder to help convert the file(s) to simulation format. The macro **JTFRAME_SIM_IODUMP** works in Verilator to simulate the IOCTL process and generate a dump file within the simulator.

Look at the cores using *mem.yaml* and at the Go source code to understand how the *mem.yaml* works. Also, look at the tool help with `jtframe mem -h`

When a *mem.yaml* file exists, *jtframe* automatically declares the **JTFRAME_MEMGEN** macro.

## Ports in the Game Module

`jtframe mem` always writes the memory ports to `mem_ports.inc`. The game module takes them by including `jtframe_game_ports.inc` in its port list:

```
    `include "jtframe_game_ports.inc"
);
```

Following the standard [naming convention](style.md) for memories, 8-bit memory ports start at memory address 0, 16-bit ports at 1 and 32-bit ports at 2.

## Address Mapping and Data Transformation during Downloading

The lines in and out of the automatic jtframe_dwnld instance can be sent through the game module in order to change the address mapping or modify the data bits. An example of this situation is _jtmikie_ in the [jtkicker](https://github.com/jotego/jtkicker) repository.

The following diagram shows how three _virtual_ multiplexers can be individually enabled in the *mem.yaml* file in order to manipulate the SDRAM programming signals.

![Multiplexers around jtframe_dwnld](ioctl_filter.svg)

## Header Table Destinations

The *mem.yaml* keys `region` and `download.prom` are described in
[jtframe-mem.md](jtframe-mem.md#header-table-destinations). When a core uses them, *jtframe mem* adds
per-entry tables for the header table (`BALUT` in `jtframe_dwnld`):

| Parameter | Per entry | Value |
|---|---|---|
| `BALUT_MAP` | — | 1: tables active |
| `BALUT_BA` | 3 bits | bank of the claiming bus |
| `BALUT_OFS` | 27 bits | bus `offset` in bytes: `{offset[SDRAMW-2:0],1'b0}`, as the SDRAM slot reads it |
| `BALUT_PROM` | 1 bit | region listed in `download.prom` |
| `BALUT_ILV` | 5 bits | log2 of the `interleave` size, 0 without interleave |

A byte at file offset *A* (header excluded) belongs to the last entry *k* whose start it has reached
(*jtframe mra* gives a region that a set lacks the start of the next one, so the later entry wins). The
in-bank byte address is *A*-start[*k*]+`OFS`[*k*]. With `ILV`[*k*]=*b*, bit *b* of that address is added to
the bank and removed from the address. PROM entries keep the file offset as `prog_addr`. The table goes
through two register stages, so the first data byte must arrive at least two clock cycles after the last
table byte. This only matters when `JTFRAME_HEADER` equals the table size; the JTFRAME loaders are much
slower than that, and simulations stop with an error if it happens. Each entry is described in a comment
above the parameters in the generated *jt\<core\>_game_sdram.v*.


# DDR3 Access from the Game (MiSTer)

Define **JTFRAME_MR_GAME_DDR** to give the game module MiSTer's DDR3 port, for memories that do not fit in the SDRAM or need its bandwidth (NARC keeps its VRAM there). The game gets the Avalon-MM signals `ddr_busy` (wait request), `ddr_burstcnt`, `ddr_addr`, `ddr_dout`, `ddr_dout_ready`, `ddr_rd`, `ddr_din`, `ddr_be` and `ddr_we`, clocked by `clk_rom` (the same as `clk` with JTFRAME_SDRAM96). The game drives the same DDR client that JTFRAME_VERTICAL and the line-frame buffer use, so it cannot be combined with JTFRAME_VERTICAL, JTFRAME_LF_BUFFER or JTFRAME_MR_DDRLOAD, and it is only available on MiSTer. Use addresses in the `{4'd3,...}` window (0x30000000), as JTFRAME's own DDR users do.

# SDRAM Timing

SDRAM clock can be shifted with respect to the internal clock (clk_rom in the diagram).

![SDRAM clock forwarded](sdram_adv.png)

![SDRAM clock forwarded](sdram_dly.png)

For small shifts, the synthesizer will be able to align the SDRAM data and clock with the internal core clock (clk_rom). But if the shift is large enough, the SDRAM may be operating at a different state and the SDRAM controller has to adjust the state count to reflect that. This is achieved by defining the macro **JTFRAME_SHIFT**. Ideally, the shift needed should be close to zero. But, some platforms synthesize better using SDRAM shifts. This cannot be changed per-core, but per-target. If the target platform shifts the clock, it will define the macro in its _target.def_ file and set the gamepll settings accordingly.

## SDRAM Clock Selection

`JTFRAME_180SHIFT` selects MiSTer's DDIO output cell, which drives the SDRAM
clock inverted relative to `clk_rom`. With the macro set to zero, MiSTer uses
the shifted PLL output instead. SiDi128 uses its own game PLL clock path.
The choice of clock output and the controller's read timing must agree.

For a core that uses the DDIO clock on MiSTer, put the enable in the core's
`cfg/macros.def` under the MiSTer target section:

```text
[mister]
JTFRAME_180SHIFT
```

Keep common settings before target-specific sections. A section applies until
the next section or the end of the file. An enable outside a target-specific
section also reaches SiDi128 and other targets. `JTFRAME_MR_DDRLOAD`, when used,
can go in the same `[mister]` section; it controls ROM loading separately from
the SDRAM clock.

`JTFRAME_SHIFT` comes from the target configuration: MiSTer sets it to one,
while SiDi128 defaults to zero. For the regular SDRAM path without
`JTFRAME_SDRAM96`, `jtframe_board_sdram` selects its internal timing using:

```text
SDRAM_SHIFT = JTFRAME_SHIFT XOR JTFRAME_180SHIFT
```

For this MiSTer DDIO / SiDi128 PLL configuration, the resolved values are:

| Run | JTFRAME_SHIFT | JTFRAME_180SHIFT | SDRAM_SHIFT |
| --- | --- | --- | --- |
| MiSTer FPGA build | 1 | 1 | 0 |
| SiDi128 FPGA build | 0 | 0 | 0 |
| MiSTer Verilator simulation, with `-u JTFRAME_180SHIFT` | 0 | 0 | 0 |
| SiDi128 Verilator simulation | 0 | 0 | 0 |

Verilator uses the game test harness and SDRAM model, without the target's
physical output-clock generation. `jtsim -mister` changes `JTFRAME_SHIFT` to
zero for Verilator, but still reads the core's `[mister]` section. When that
section enables `JTFRAME_180SHIFT`, add `-u JTFRAME_180SHIFT` to the simulation
command. The missing macro defaults to zero in the HDL. Leaving it enabled
selects `SDRAM_SHIFT=1` and samples the modeled read burst one cycle early.
The ROM file and downloaded banks can then be correct while the CPU receives
incorrect reset vectors.

Target sections match board names even during simulation. Keep the hardware
enable in `[mister]` and apply the simulation override in the core's simulation
launcher. See [simulation commands](sim.md#sdram-clock-selection).
Simulation checks the model; FPGA timing analysis and board testing validate
the physical clock choice.

# SDRAM Controller

There are three different SDRAM controllers in JTFRAME. They all work and are stable, however only the latest one is connected to jtframe_board. The others are left for reference.

## ROM Caches and Bank Burst Sizes

For bank-based ROM clients, `JTFRAME_BAn_LEN` sets the bank's read burst
size in bits, while `data_width` sets the word width returned to each
client. `cache_size` selects either the legacy burst buffer, a small cache
of requested words, or a larger cache of complete bursts.

See [SDRAM ROM caches and burst sizes](rom-caches.md) for supported
combinations, cache tags, fill behavior and guidance on choosing settings.

## SDRAM Refresh Rate

The SDRAM controller is set to go into refresh mode once every 64us, regardless of the core frequency. The numerical constants used to calculate the clock divider are set by `jtframe cfgstr` during compilation. These constants are contained in macros named `JTFRAME_RFSH_*`

## JTFRAME_SDRAM

**jtframe_sdram** is a generic SDRAM controller that runs up to 48MHz because it is designed for CL=2. It mainly serves for reading ROMs from the SDRAM but it has some support for writing (apart from the initial ROM download process).

This module may result in timing errors in MiSTer because sometimes the compiler does not assign the input flip flops from SDRAM_DQ at the pads. In order to avoid this, you can define the macro **JTFRAME_SDRAM_REPACK**. This will add one extra stage of data latching, which seems to allow the fitter to use the pad flip flops. This does delay data availability by one clock cycle. Some cores in MiSTer do synthesize with pad FF without the need of this option. Use it if you find setup timing violation about the SDRAM_DQ pins.

SDRAM is treated in top level modules as a read-only memory (except for the download process). If the game core needs to write to the SDRAM the **JTFRAME_WRITEBACK** macro must be defined.

[1:0] prog_bank     bank used during SDRAM programming
[1:0] sdram_bank    bank used during regular SDRAM use

These signals should be used in combination with the rest of prog_ and sdram_ signals in order to control the SDRAM.

The data bus is held down all the time and only released when the SDRAM is expected to use it. This behaviour can be reverted using **JTFRAME_NOHOLDBUS**. When this macro is defined, the bus will only be held while writing data and released the rest of the time. For 48MHz operation, holding the bus works better. For 96MHz it does not seem to matter.

In simulation data from the SDRAM can be double checked in the jtframe_rom/ram_xslots modules if **JTFRAME_SDRAM_CHECK** is defined. The simulation will stop if the read data does not meet the expected values.

## JTFRAME_BURST_SDRAM

**jtframe_burst_sdram** is a sequential burst controller with the same SDRAM
pinout and programming interface used by **jtframe_sdram64**. During normal
operation it exposes a single runtime port with `ack`, `dst`, `dok` and `rdy`
handshakes for short or full-page read and write bursts.

See [JTFRAME Burst SDRAM](burst_sdram.md) for the runtime interface and usage
details.

## SDRAM Catalogue

ID  | Part No          | Units | Size
----|------------------|-------|-----
  1 | AS4C32M16SB-6TIN |    2  | 128
  2 | W9825G6KH-6      |    1  |  32
  3 | AS4C16M16SA-6TCN |    1  |  32
  4 | AS4C32M16SB-7TCN |    2  | 128
  5 | W9825G6KH-6      |    1  |  32
  6 | AS4C32M8SA -7TCN |    2  |  64
  7 | AS4C32M8SA -7TCN |    4  | 128
8,9 | AS4C32M16SB-6TIN |    2  | 128

All time values in ns, capacitance in pF

Part No           | Op. Current (mA) | Ci     | Ci/o | tRRD  | tRP    | tAC CL=2 | tOH | tHZ
------------------|------------------|--------|------|-------|--------|----------|-----|-----
AS4C16M16SA -6/-7 |  60/55 (1 bank)  | 2-4    |  4-6 | 12/14 | 18/21  | 6/6      | 2.5 | 5/5.4
AS4C32M16SA -6/-7 | 120/110(1 bank)  |3.5-5.5 |  4-6 | 12/14 | 18/21  | 6/6      | 2.5 | 5/5.4
AS4C32M8SA  -6/-7 |  60/55 (1 bank)  | 2-4    |  4-6 | 12/14 | 18/21  | 6/6      | 2.5 | 5/5.4
W9825G6KH-6       |   60             | <3.8   | <6.5 |  15   |  15    | 6        |  3  | 6

## Maximum Current (MiST)

MiST uses a single SDRAM module, with about 4pF per pin. In order to charge it up to 3.3V in 4ns we need 3.3mA. Current per pin is limited to 4mA in order to prevent noise.

## SDRAM Header (MiSTer)

Pin view with SDRAM on top, ethernet cable on the bottom right

DQ1 DQ3 DQ5 DQ7 DQ14 NC  DQ13 DQ11 DQ9 DQ12  A9 A7 A5 WE VDD CAS CS1 BA1 BA0 A2
DQ0 DQ2 DQ4 DQ6 DQ15 GND DQ12 DQ10 DQ3 CLK  A11 A8 A6 A4 GND RAS BA0 A10 A1  A3

## SDRAM Electrical Problems (MiSTer)

On MiSTer SDRAM modules as of December 2020 have a severe VDD ripple. VDD can go above 4V and reach 2.4V. 32MB modules are slightly better.

MiSTer SDRAM modules also suffer of intersymbol interference. Although it is not clear which lines couple more closely -no layout parasitics for any board are available- setting the DQ bus from the FPGA for a write at the time of RAS showed worse results than setting it at CAS time for Contra core using the sdram_bank controller (based on 7e93cc5 commit).

Measurements of A3 line and VDD (SDRAM module #4 with 10uF electrolytic added):

Slew Rate  |  Max V(A3)  | Min V(A3)  | tr/tf (ns)
-----------|-------------|------------|-----------
Fast (2)   | 3.92        | -0.92      |  3
Slow (0)   | 3.76        | -0.60      |  4

VDD ripple also improves with slower slew rates (module #8):

Slew Rate  | Max VDD  | Min VDD
-----------|----------|---------
Fast (2)   |   4.12   |  2.58
Slow (0)   |   3.98   |  2.74


Using the slowest slew rate fixes Contra load on all tested modules, regardless of when DQ is set at write time:

Module | DQ at RAS   |  DQ at CAS
-------|-------------|-------------
       | fast | slow | fast | slow
-------|------|------|------|------
1      |  NG  | OK   | OK   |  OK
2      |  NG  | OK   | NG   |  OK
3      |  OK  | OK   | NG   |  OK
4      |  NG  | OK   | OK   |  OK
7      |  NG  | OK   | NG   |  OK
8      |  NG  | OK   | OK   |  OK
9      |  NG  | OK   | OK   |  OK
-------|------|------|------|------
Fails  |   6  |  0   |  3   |   0

Faster slew rates mean more current going through the connector, thus more ripple at both the signal pin and VDD. So both problems become better. This doesn't mean they are completely solved. VDD ripple is still out of spec with the current capacitor set used. And slowing down further the bus should also help.

## SDRAM Clock Shift

I made a clock shift sweep using JTCONTRA commit 5633ee41. These are the results of valid values:

Module | Min  |  Max  | Remarks
-------|------|-------|---------
1      | 3.5  | 8.25  |
2      | 2.5  | 8.5   | 32MB
3      | 2.5  | 8.75  | 32MB
4      | 3.0  | 8.0   | 10uF added
7      | 4.0  | 8.25  | min improved to 3.5ns by adding 33uF
8      | 3.5  | 8.0   |
9      | 3.25 | 8.25  |
AV sys | 3.0  | 8.25  | Same results with fan on/off

The wider the difference is between max and min, the cleaner signals are.

Most cores in the official MiSTer repository seem to use a strategy of a full 180º clock shift. This has the advantage of providing an accurate value of the clock at the pin as it can be generated using an IO primitive. However, it means that the last word of the burst is read with the bus at high impedance, so it has a higher potential for failures. It helps when timing cannot be met as it simplifies internal routing. Enable it with **JTFRAME_180SHIFT**

### Read Data Capture (MiSTer)

At 48 MHz, `jtframe_sdram64` latches `SDRAM_DQ` with `clk48sh`, the clock that drives
the SDRAM_CLK pin. The data is then read by `clk` on the next edge, with the same
latency as before. Capturing it with `clk` itself fails setup by about 2.5 ns in the
slow timing corner, as `clk48sh` lags `clk` by about 90 degrees.

With JTFRAME_180SHIFT, SDRAM_CLK is the inverted `clk_rom`. The output and input pad
delays put the read data about 1.5 cycles after the internal SDRAM clock edge, so the
rising edge of `clk_rom` captures it one and a half cycles after that edge, and the SDC
files declare a two-cycle setup multicycle for it. A falling-edge capture would take the
data one cycle earlier than the controller expects (ktiger and wardnr boot to black).
At 96 MHz the data is also captured by `clk` with the same two-cycle multicycle.

`sdram_clk48.sdc` and `sdram_clk96.sdc` constrain the SDRAM pins with the data sheet
values used for MiST: tAC 6 ns and tOH 3 ns for reads, tDS 1.5 ns and tDH 0.8 ns for
commands, addresses and write data.

## CRT-VGA Configuration (Pocket)

For setting the configuration of an Analog video output in Analogue Pocket, a bus ([11:0] crt_cfg) has been set to carry the following information:


Bit | Use                                        |
----|--------------------------------------------|
11  | Enable Analogic Video Output               |
10  | Bypass Video Mist Module and direct assign |
 9  | Set YPbPr output                           |
 8  | Set Composite Video (default to NTSC)      |
 7  | Enable PAL Composite Video                 |
 6  | Unused                                     |
 5  | Enable Composite Sync                      |
 4  | Enable Bandwidth effect                    |
 3  | Enable Sync-on-Green (SOG)                 |
1,2 | Scanlines mode selection                   |
 0  | Scandoubler Enabler                        |


 ## SNAC Controllers Configuration (Pocket)

For setting the configuration of a SNAC Controller in Analogue Pocket, a bus ([4:0] snac_config) has been set to carry the following information:


Bit | Use                              |
----|----------------------------------|
4-0 | SNAC type of controller/adapter  |


 BUS VALUE |  SNAC Adapter    |  FUNCTION                |
-----------|------------------|--------------------------|
   0x0     |  None            |  disables SNAC interface |
   0x1     |  DB15 Normal     |  1/2 players             |
   0x2     |  NES             |  1/2 players             |
   0x3     |  SNES            |  1/2 players             |
   0x4     |  PCE 2BTN/6BTN   |  1 player                |
   0x6     |  PCE Multitap    |  allows 4 players        |
