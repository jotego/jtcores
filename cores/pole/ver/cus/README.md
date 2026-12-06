# jtpole_cus replay bench

`test.v` replays the Z80 side of a MAME `polepos` run into `jtpole_cus`
(06XX, 51XX, 53XX, ADC0804, steering and pedal converters) and
`jtpole_sndcus` (52XX, 54XX), and compares with MAME:

- every byte the Z80 reads from 9000/9100 (06XX data and control),
- every ADC0804 result and READY bit 3 (ADC /INTR) at every Z80 read of
  A000, which checks the conversion time,
- the NMI times: each MAME NMI entry (Z80 at 0066) must come 11 to 40 Z80
  cycles after an NMI edge of the 06XX, and every edge must be claimed,
- the coin counters: number of CC1 and CC2 pulses and their frames,
- the 52XX DAC writes, value by value, and their number,
- the 54XX outputs as histograms per frame: for each frame, how many OUTO
  writes leave each {out1, out0} value (within 3) and how many out2 writes
  happen (within 3); out2 values per 32-frame window (within 10% + 8). The
  stream order is not compared: the noise loops start from the command
  arrival time, which differs from MAME's by a fraction of an instruction,
  and the type C square wave then starts in another phase,
- the length of both streams (all writes up to the last replayed frame),
- while the steering moves, the 53XX steering count must stay within four
  units of MAME's.

clk runs at 6.144 MHz with `pxl_cen` always high, so one stimulus tick is
one clk cycle. MAME's time 0 is the start of VBLANK (line 240, hpos 0):
`hdump = tick % 384`, `vdump = (tick/384 + 240) % 264`. The ROMs come from
`$JTROOT/rom/polepos.rom` (`jtframe mra pole`).

MAME takes a programmatic change of a `PORT_TOGGLE` field (the gear) one
frame late; the bench delays the gear button by one frame to match. The core
gets the gear as a lever level (`JTFRAME_LEVER`), so the bench flips that
level on each press itself, as the framework does in Toggle mode.

## Reference runs

The MAME logs come from the copyrighted game ROMs, so they are not in git.
`mkref.sh [dir]` makes them (default `ref/` in this folder, ignored by git)
with MAME 0.289 (`~/mame/kcpu/mame` has `polepos`; the installed 0.264
build has the old 52XX timer; `MAME=<binary>` picks another one). It needs
the MAME ROM set and `$JTROOT/rom/polepos.rom` (`jtframe mra pole`). Both
MAME runs take about two minutes.

| file                         | MAME run                                                                                                                                                                                                                                                                                                                                                                         |
| ---------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `play.txt`                   | 1780 frames, default DIP switches. Coin 1 at frame 700 (8 frames); gas pedal to 0x90 at frame 760; steering from frame 1500: +3 units per frame for 40 frames, -3 for 80, +3 for 40 (it makes the car skid: 54XX type C); brake button from frame 1670 for 20 frames (pedal ramp 0x10 per frame up and down); coin 2 at 1700, service coin at 1715, gear button at 1730 and 1750 |
| `play.txt.52`, `play.txt.54` | 52XX and 54XX output writes of the same run, with the frame of each write                                                                                                                                                                                                                                                                                                        |
| `dsw.txt`                    | 330 frames, DSWA=35 DSWB=C6 (no value reads the same bit-reversed), coin at frame 300                                                                                                                                                                                                                                                                                            |

54XX coverage: the run sends type B (2x/4x, the start-up sound) and type C
(6x parameters and 7x volume every frame; the volume is non-zero during the
skid). No scenario tried sent a type A command (1x/3x): runs of up to 3200
frames with hard steering at full speed only gave types B and C. out0 stays
0 in the whole run.

`mkref.sh` runs `pole06.lua` in MAME and merges its two logs with
`mklog.py`. By hand:

```bash
W=<scratch>; mkdir -p $W/nv $W/cfg; cd $W
MCU=1 COIN=700 GAS=760 STEER=1500 SRATE=3 EXTRA=1670 NF=1780 LOG=$W/lua.log \
env -u DISPLAY -u WAYLAND_DISPLAY SDL_VIDEODRIVER=dummy \
SDL_AUDIODRIVER=dummy timeout 5m mame polepos -video none -sound none -nothrottle \
-skip_gameinfo -autoboot_delay 0 -nvram_directory $W/nv -cfg_directory $W/cfg \
-debug -debugger none -log -autoboot_script $PWD/pole06.lua
python3 mklog.py error.log lua.log $JTROOT/rom/polepos.rom play.txt
# DIP run: DSWA=35 DSWB=C6 COIN=300 GAS=0 STEER=0 NF=330, MCU unset, output dsw.txt
```

`mklog.py` adds to each Z80 access the cycles between the start of its
instruction (what the debugger logs) and its memory cycle. Without it, about
one control write in nine lands on the wrong side of a 64H edge and the NMI
train starts one 64H period early.

## Runs

This is not a simunit test: it needs the ROMs and the MAME logs.

- `run.sh <dir> [macros]`: whole run with Verilator (about two minutes for
  `play.txt`). `REF=<dir>` points to the `mkref.sh` output when it is not
  `ref/`. `-DSIM_BOOT` replays frames 240-300 of `play.txt` only (the MCUs
  leave reset at frame 242; boot handshake, switch mode, 54XX start-up
  sound) and `-DSIM_DSW` frames 240-330 of `dsw.txt` (the DIP run).
  `-DSTEER_SRC=1` steers with the D-pad (joystick bits 0-1), the
  default with the dial quadrature. `-DPCM_LAT=n` delays the speech
  ROM by n clk cycles (the jtpole_sndcus check stops the run from 24 on).
- Mutation runs: `/nobackup/tasks/polepos/scripts/trackB/mut.sh` (written
  for the old `init.go` flow: copy the `mkref.sh` files instead).

## Results (2026-11-28)

`play.txt`, whole run, for each steering source:

| phase                                                     |           reads |     ADC |   READY |      NMI |
| --------------------------------------------------------- | --------------: | ------: | ------: | -------: |
| frames 0-699 (boot)                                       | 15384, 0 errors |  907, 0 | 4555, 0 | 16341, 0 |
| frames 700-1499 (coin, gas)                               |        25601, 0 | 1600, 0 | 7969, 0 | 28803, 0 |
| frames 1500-1780 (steering, brake, coin 2, service, gear) |         8400, 0 |  559, 0 | 2247, 0 | 10080, 0 |

- steering: 560 count reads; largest difference with MAME 0 (dial), 2
  (D-pad)
- coin counters: CC1 at frame 706, CC2 at frame 1706, as MAME
- 52XX: 101463 writes, 0 errors; 54XX: 151526 writes (MAME 151523), 1672
  O histogram cells, 1779 out2 frames and 61 out2 windows, 0 errors. MAME
  has 2021 non-zero out1 writes and 846 non-zero out2 writes
- `dsw.txt` (`-DSIM_DSW`): 3545 reads, 167 ADC, 833 READY, 3021 NMI, 0 errors

Mutations caught (all FAIL): 51XX TC inverted, no read stretch, 64H edge
half a period off, steering direction, D-pad left/right swapped,
SB0 inverted, ADC conversion of 10 clocks, ADC /INTR stuck high, gear not
toggled, coin 1/coin 2 swapped, DSWA or DSWB bit-reversed, 54XX out0/out1
swapped, out2 on R8-R11, 52XX strobe on OUTO, speech ROM latency of 30 clk,
service coin not connected, pedal ramp of 0x20 per frame.
