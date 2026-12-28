# Argus for FPGA

Argus is a vertical shooter developed by NMK and released under licence by Jaleco in 1986. Jose Tejada designed this core from an original two-board Argus set. The project started with an earlier [Argus core by Fulvio Venturelli](https://github.com/jotego/jtcores/pull/1388), written without schematics. It motivated the purchase of the board and all the work that followed. The [complete KiCad schematics](sch/argus/argus.kicad_sch) cover the [CPU and sound board](sch/argus/cpu.kicad_sch), the [video board](sch/argus/video.kicad_sch) and the two ribbon cables between them.

The game uses an eight-way joystick and two buttons, **Shoot** and **Bomb**. The display combines a ROM landscape, a second scrolling tile layer, text and up to 96 sprites. The YM2203 supplies FM sound and three PSG channels.

## The board and the FPGA

The [Verilog board model](model/jtargus_board.v) follows the schematics so that individual circuits can be tested against the KiCad netlist. The [FPGA core](hdl/jtargus_game.v) shares the CPU, sound, sprite DMA, priority and colour arithmetic with that model. [files.yaml](cfg/files.yaml) lists the modules used for synthesis.

* **Sprites.** The board stores a full 256 × 256 sprite image. The FPGA draws the next line while displaying the current one. Two 512-byte line buffers replace 64 KiB of pixel memory. Both implementations copy the same sprite list during vertical blanking and draw in list order, so the change preserves sprite priority and adds no frame of delay.
* **Tile layers.** The board sequences ROM and RAM accesses with counters and latches. The FPGA uses dual-port RAM and fetches graphics from SDRAM ahead of the beam. The [display test](ver/display/test.sv) checks the resulting pixels in both screen orientations, including delayed ROM reads.
* **Timing.** The FPGA uses JTFRAME video counters and keeps the board’s earlier vertical count transition for the main CPU. This preserves the timing of the interrupts and sprite transfer relative to the raster.

## Comparison with MAME

The [Argus driver](https://github.com/mamedev/mame/blob/mame0289/src/mame/jaleco/argus.cpp) in MAME 0.289 uses the same 256 × 224 active area before rotation and the same 1.5 MHz YM2203 clock.

| Setting | FPGA | MAME 0.289 |
| --- | --- | --- |
| Main Z80 | 6 MHz | 5 MHz |
| Sound Z80 | 4 MHz | 5 MHz |
| Refresh rate | 53.51 Hz (6 MHz, 384 × 292) | 54 Hz |

The FPGA uses the two mirror bits in the [background map](hdl/jtargus_scroll.v) to join reflected sections of the landscape. [MAME’s tile decoder](https://github.com/mamedev/mame/blob/mame0289/src/mame/jaleco/argus_v.cpp) ignores these bits. Bright translucent sprites can also differ. The [FPGA adder](hdl/jtargus_adder.v) follows the [video schematic](sch/argus/video_add.kicad_sch) and folds a four-bit sum of 16 to 15 and 17 to 14, while MAME clamps both to maximum brightness.

## Support

[Support Jotego on Patreon](https://patreon.com/jotego) to help fund PCB research and new FPGA cores. [Patreon members](https://www.patreon.com/jotego/posts) can also follow development and download beta releases.
