# Pole Position CPU boards

The Z80 and the two Z8002 of the CPU board, their memory maps and the
Z80-side customs. The shared bus between them is in `doc/bus.md`. Item
numbers refer to `doc/mame-diffs.md`.

## Board and MAME names

| board                           | MAME   | reset | `jtz8000_dual` |
|---------------------------------|--------|-------|----------------|
| Microprocessor A (sheet 5A, 3A) | `sub2` | RESA  | CPU 1          |
| Microprocessor B (sheet 5B, 4N) | `sub1` | RESB  | CPU 0          |

In the RTL, index 1 (`s1_*`, `rom1_*`) is `sub1` and index 2 is `sub2`. The
signals of `jtpole_game.v` were fixed in phase P0: later work changes the
submodules, not that file nor `cfg/mem.yaml`.

`jtpole_game.v` has a debug aid outside release builds: player 2 button 1
(CAB "2b1") adds one to the `debug_bus` value seen by the core, so hardware
captures can step through the `st_dout` pages without a keyboard.

## CPU clock phase (`jtpole_tstate`)

The Z80 and both Z8002 run on CCK = /1H (sheet 6A, 7N inverter), so one
T-state lasts two pixels: four `pxl2_cen` (12.288 MHz) steps. The module
tells which of the four steps the current `pxl2_cen` executes.

A T-state starts when `hdump` becomes even (the rising edge of CCK = /1H).
`hdump` changes on `pxl_cen`, which coincides with every other `pxl2_cen`, so
the step 0 enable is the `pxl2_cen` that sees `hdump[0]=1` for the second time
in a row. `jtpole_sub` and `jtpole_bus` use their own instance, so they stay
in step.

## Z80 subsystem (`jtpole_main`)

Sheets 6A, 6B, 8A, 8B: Z80 7D, PAL-3 decoder, LS259 8E, watchdog, IRQ
flip-flop, READY buffer, battery RAM, ADC0804, 06XX and the 51XX/53XX I/O
MCUs (`u_cus`).

| address   | device               |
|-----------|----------------------|
| 0000-2FFF | ROM                  |
| 3000-37FF | NVRAM                |
| 4000-57FF | video RAMs, low byte |
| 8000-83FF | sound RAM            |
| 9000/9100 | 06XX                 |
| A000      | READY / LS259        |
| A100      | watchdog             |
| A200/A300 | engine (XSOUND/XSON) |
| I/O 00    | ADC0804              |

Unmapped reads give 0, as in MAME.

The Z80 clock is CCK = 1H, the clock of the Z8002 too (sheet 6A): one Z80
T-state per T-state of `jtpole_tstate`. ROM reads from SDRAM stretch the clock
(`jtframe_z80wait`, with recovery); the shared bus answers with WAIT
(WREQSYS) through the real WAIT pin.

Z80 board reset: power-up reset or watchdog. With `NOMAIN` (scene
simulation) the Z80 stays in reset, so the LS259 holds both Z8002 in reset
too and no CPU touches the video RAMs or registers.

READY buffer 8F (sheet 8A): bit 1 is 128V through the non-inverting LS367,
and 128V is `vdump[7]` (custom 07 2F). MAME inverts it (`pp.cpp:295-296`,
bit 1 low from line 128; item 16). Bit 3 is the ADC /INTR.

## Z8002 pair (`jtpole_sub`)

Sheets 5A, 5B: `jtz8000_dual`, program ROM decode, NVI flip-flops, 6000 NVI
enable latch, resets from the LS259, PP2 IC25. The map is the same for both
CPUs:

| address               | access                                               |
|-----------------------|------------------------------------------------------|
| 0000-3FFF             | ROM                                                  |
| 4000-5FFF             | PP2: sub2 ROM; sub1 IC25 (`ic25`) or ROM (polepos2b) |
| 6000-7FFF             | write: NVI enable, bit 0, private to each CPU        |
| 8000-AFFF, C000, C100 | shared bus                                           |

The ROM buses give the even byte (D15-8) in `rom_data[15:8]`. The MRA loads
the sub ROMs with `reverse=true`, which puts the even byte in the upper half
of the 16-bit SDRAM word, so the bus data go straight to the CPU. The
`s1_*`/`s2_*` buses carry every CPU transaction; `jtpole_bus` decides what
belongs to the shared bus (A15=1). `s1_din`/`s2_din` and `s1_wait`/`s2_wait`
come from it.

PP2 IC25 is a signed x unsigned 8-bit multiplier (`pp.cpp:259-283`). The word
offset bits 7-0 (A8-A1) are the operand. A9=0 loads the signed operand and
returns the low byte of the last result; A9=1 loads the unsigned operand,
returns the high byte and then multiplies. There is one update per read,
when DS goes high again (the address is still valid then). The product is
taken one clock later from registered operands.

NVI (sheets 5A/5B, two LS74 per CPU): the first flip-flop stores D0 on a write
to 6000-7FFF (NMIACK from PAL-1); the second one is set by the VBLANK rising
edge and held clear while the first one is 0. Its /Q drives /NVI. RESA/RESB
do not clear them.

Debug monitors:

- NVI budget (`hmax`): longest time from the VBLANK edge to the handler
  enabling NVI again, in units of 256 CPU clocks (one frame is 198).
- Lost NVI counters for `debug_view` (saturate at FF). After the first NVI of
  a CPU, a VBLANK edge that finds the previous request still pending, or the
  enable still off (handler longer than a frame), is a lost NVI. The boot code
  runs with the enable off, so nothing counts before the first NVI.
- Simulation: latency wrapper stalls, NVI handler length (from the interrupt
  entry to the instruction after IRET, in CPU clocks), NVIs lost because the
  enable was off at VBLANK. With `POLE_TRACE`, every instruction goes to
  `sub1.trace` / `sub2.trace` as "frame pc ir". `POLE_TRACE` or `POLE_NVILOG`
  write every handler length to `nvi.log`.

## Z80-side customs and inputs (`jtpole_cus`)

Sheets 8A, 8B: 06XX 9H, 51XX 9M, 53XX 9K, ADC0804 8J, DIP switches, steering
and pedal converters, coin counters. The 52XX and 54XX are in
`jtpole_sndcus`, reached through `n06_*`. The customs are described in
`modules/jtnamco/README.md`.

Clock enables come from the H counter (`hdump[0]` = 1H, 3.072 MHz):

| clock | source | frequency                                     |
|-------|--------|-----------------------------------------------|
| MCU   | 2H     | 1.536 MHz, the MB8843 divides it by 6 inside  |
| 06XX  | 64H    | 48 kHz, active on the falling edge as in MAME |
| ADC   | 8H     | 384 kHz                                       |

Pause (`dip_pause` low) stops these enables with the Z80, so a 06XX transfer
is not cut and the MCUs do not run on their own.

Z80 interface: 9000 (data) and 9100 (control) with mirrors, A8 selects. I/O 00
is the ADC0804.

51XX R8-R15 carry IN0 (MAME IN0): SEL (unused), gear, start, unused, coin 1,
coin 2, service coin, test. The start line SB1 is SB0 looped back by the
harness (MAME: active-low custom field, so the value read is SB0; item 27).

## ADC0804 (`jtpole_adc`)

ADC0804 8J (sheet 8A), clocked by 8H. A write starts a conversion, which
samples the input after 74 clock periods (MAME `adc0804.cpp`; the data sheet
gives 66-73 plus up to 8 periods of synchronisation) and then pulls INTR low.
A read or a write releases INTR. A write during a conversion restarts it
(data sheet section 2.7; MAME ignores it). The game never does it (item 29).
