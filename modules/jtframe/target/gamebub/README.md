# Game Bub Rev 4

Build from a JTCORES checkout using the standard commands.

```sh
source setprj.sh
jtcore gng -t gamebub
```

The target lives in `modules/jtframe/target/gamebub/`. Edit that directory
and the core's `cfg/` files. The contents of `cores/gng/gamebub/` are generated.
The build log is `log/gamebub/jtgng.log`.

## One-time setup

* Initialize the pinned [Game Bub framework](https://github.com/gamebub/framework)
  submodule at `modules/jtframe/target/gamebub/framework` and the core's
  regular dependencies. GNG uses `modules/jt12` and its nested JT49.
  A recursive submodule checkout covers all three.
* Use the usual JTFRAME host tools including Go and Verilator. The existing
  `--nolinter` flag is available when running the linter separately.
* With Vivado on PATH, install Artix-7 support for `xc7a100tcsg324-1`,
  Python 3.12 or newer, make and curl. The official framework requires
  Vivado 2023.2 or newer.
* Without Vivado on PATH, start Docker with the local
  `gamebub-vivado:2025.2` image installed. The image contains the FPGA
  tools. JTFRAME generation and lint still run on the host. The build
  uses Linux amd64, mounts the generated project at `/work`, and caches
  dependencies in the Docker volume `gamebub-cache`. Mill downloads
  dependencies on the first run. The Docker invocation includes
  `--init --shm-size=1g` automatically. On Apple Silicon the default
  container settings stalled after synthesis during testing.

## Build and install

`jtcore` resolves the usual core and target macros, memory, registers and
source lists. `jtframe files syn` stages the selected sources under `rtl/`
because the official framework scans that directory. The shared build
command runs Mill and checks the routed Vivado timing report before copying
the package. Use `--clean`, `--output`, `--nocopy`, `--skip`, `-d` and
`-u` as for other targets. Quartus seeds, SignalTap, netlist simulation
and JTAG programming are unavailable for this target.

Copy the corresponding folder from `release/gamebub/cores/` to `/cores/`
on the microSD card for firmware 1.1 or later. Keep all files together.
Select the assembled `.rom` separately. Select inserts a coin and Start
starts player one. Only the player-one controls are wired.

| Build | Core folder | ROM | Controls |
| --- | --- | --- | --- |
| `jtcore gng -t gamebub` | `JTFRAME.GNG` | `gng.rom` | A fires, B jumps |
| `jtcore riders -t gamebub` | `JTFRAME.RIDERS` | `ssriders.rom` | A shoots, B jumps |
| `jtcore outrun -t gamebub` | `JTFRAME.OUTRUN` | `outrun.rom` | Left/right steer, A accelerates, B brakes, X toggles gear |

The standard MRA command produces these files in `rom/`. Use `--path`
to select a directory of MAME ZIPs outside `~/.mame/roms`.

```sh
jtframe mra gng --setname gng --skipPocket
jtframe mra riders --setname ssriders --skipPocket
jtframe mra outrun --setname outrun --skipPocket
```

## Current support

Riders targets Sunset Riders (4 Players ver EAC). The package includes
`default.ram`, the 128-byte EAC EEPROM extracted from the core's existing
MRA defaults. The firmware loads it automatically at startup. Out Run
targets the unencrypted sitdown/upright Rev B set and uses the core's
internal sprite line buffer. Neither package supports persistent saves.

The `[gamebub]` section of a core's `cfg/macros.def` can set
`GAMEBUB_TITLE`, `GAMEBUB_DIP` and `GAMEBUB_MAX_ROM`. Defaults are the core
name, all DIP bits high and 32 MiB respectively. Set `GAMEBUB_NVRAM` to
a parent set name to package its default RAM image as read-only file 1.

The 50 MHz reference drives the MMCM. GNG and Riders share a 48 MHz
system clock, 30 MHz display and 171.429 MHz SPI. Out Run uses the pll6293
profile with a 50.3125 MHz system clock, 29.596 MHz display and
167.708 MHz SPI. Video uses the four most significant bits of each color
channel. GNG outputs 256×224 with mono audio on both channels. Riders
and Out Run output 320×224 with stereo audio.

One 32 MiB chip is enabled through SdramV0. The SDRAM clock is shifted
135 degrees after the system edge with `JTFRAME_SHIFT=1`. External SDRAM
input and output delays are not yet constrained. Vivado also reports
unconstrained pins on the framework's HDMI audio clock. A passing
timing report leaves the SDRAM interface and gameplay to verify on hardware.
Cores requiring 96 MHz SDRAM, two chips or other clock families need further work.

## Simulation

After generating GNG, run the target test from the repository root with
Icarus Verilog installed.

```sh
FRAME=1 modules/jtframe/target/gamebub/ver/test.sh
```

This drives the host interface, reset, controls and four SDRAM banks
with synthetic data. It checks readback through the main CPU ROM slot
at three access times and counts active lines and pixels in a frame.
Omit `FRAME=1` for the shorter checks. The test uses behavioral clocks
and does not boot a game.
