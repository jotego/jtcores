# jtpole_sound replay bench

`test.v` replays the Z80 side of a MAME `polepos` run into `jtpole_sound`
(WSG, engine, 52XX/54XX through a `jtcus06`, analogue model) and records its
outputs. `compare.py` checks them against the same MAME run: its WAV, its
52XX/54XX outputs (MCU=1 log) and floating point models of the board built
from `doc/sndcoef.py`.

## Files

| file                           | use                                                                                                                                     |
| ------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------- |
| `polesnd.lua`                  | MAME autoboot script (from `ver/cus/pole06.lua`): adds the Z80 writes to 83C0-83FF (and mirrors), A200 and A300                         |
| `mksnd.py`                     | merges `error.log` and the Lua log into the stimulus (`ver/cus/mklog.py` plus event types 8-10)                                         |
| `test.v`, `gather.f`, `run.sh` | Verilator bench. clk = 49.152 MHz, `pxl_cen` every 8 clk, one stimulus tick per pixel                                                   |
| `compare.py`                   | analysis, prints PASS or the failed checks                                                                                              |
| `eng7497.py`                   | engine DAC stream with the two 7497 against MAME's uniform rate (spectra)                                                               |
| `mkref.sh`                     | runs MAME and `mksnd.py`: writes the reference run (`snd.txt`, `snd.txt.52`, `snd.txt.54`, `mame.wav`) to `ref/` or to the folder given |

## Checks of compare.py

1. neither output is silent
2. WSG: the accumulator of every voice advances by 792 x frequency per frame
3. engine: ADCLK pulses equal a Python model of the two 7497, exact and cumulative
4. 52XX/54XX: (a) the sequence of output changes equals MAME's (difflib ratio >= 0.98) and
   99 % of the changes come within one frame of MAME's; (b) the CHANL1-4 filter outputs
   follow a floating point model fed with MAME's values, 95 % of the active frames within
   1 dB; (c) where a DAC input stays constant for 60 frames, its filter output is exactly 0
5. WSG nodes: standard deviation (within 1 dB) and mean (within 20 mV) of GAIN1-4 in
   steady stretches against a floating point model of sheet 7B
6. pitch: isolated WSG notes and the engine against MAME's WAV (engine: against the ratio of
   the board and MAME formulas), within 0.5 %
7. onsets of the RTL mix within one frame of MAME's

`OVR=<dir> run.sh ...` replaces RTL files by those in `<dir>` with the same name. These
mutations must FAIL (1520 frames): GAIN1/GAIN3 swapped in `jtpole_wsg`, CHANL1/CHANL3
swapped in `jtpole_snd_ana`, 12B B0 tied high in `jtpole_eng`.

## Reference run

The reference files come from the copyrighted game ROMs, so they are not in
git. `mkref.sh [dir]` makes them (default `ref/` here, ignored by git) in a
few seconds. It needs MAME 0.289 (`~/mame/kcpu/mame`, or `MAME=<binary>`),
the MAME ROM set and `$JTROOT/rom/polepos.rom` (`jtframe mra pole`). This is
not a simunit test.

2400 frames (40 s): power-up, attract mode,
coin 1 at frame 700, gas pedal at frame 900 (qualifying lap from about frame 1050), steering
sweep from frame 1000. The attract run never drives the 54XX out0/out2: with `F54=1200,2300`
a memory tap turns the game's 54XX command 0x70 (type C volume 0) into 0x7F in those frames,
so CHANL1 (out2) plays too; mksnd.py applies the same change to the stimulus.

What `mkref.sh` does:

```bash
W=<scratch>; mkdir -p $W/nv $W/cfg; cd $W
F54=1200,2300 MCU=1 NF=2400 LOG=$W/lua.log env -u DISPLAY -u WAYLAND_DISPLAY SDL_VIDEODRIVER=dummy \
SDL_AUDIODRIVER=dummy timeout 10m ~/mame/kcpu/mame polepos -video none -sound sdl \
-samplerate 48000 -wavwrite $W/mame.wav -nothrottle -skip_gameinfo -autoboot_delay 0 \
-nvram_directory $W/nv -cfg_directory $W/cfg -debug -debugger none -log \
-autoboot_script $JTROOT/cores/pole/ver/sound/polesnd.lua
F54=1200,2300 python3 $JTROOT/cores/pole/ver/sound/mksnd.py error.log lua.log $JTROOT/rom/polepos.rom snd.txt
```

`-sound none` gives an empty WAV: use `-sound sdl` with the dummy SDL driver.
The WAV has four channels (front left/right, rear left/right); `compare.py`
folds them like the core (left = front left + rear left).

`MCU=1` in the environment of MAME gives the 52XX/54XX writes (`snd.txt.52`,
`snd.txt.54`).

## Run

```bash
./mkref.sh                             # ref/snd.txt*, ref/mame.wav
./run.sh <work dir> ref/snd.txt        # whole run, about 20 minutes
python3 compare.py <work dir> ref/mame.wav ref/snd.txt
```

`-DEND_FRAME=n` in `run.sh` stops earlier.
