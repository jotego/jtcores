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

Copy the entire `release/gamebub/cores/JTFRAME.GNG/` folder to
`/cores/JTFRAME.GNG/` on the microSD card for firmware 1.1 or later.
It contains `jtgng.bit`, `core.json` and `files.json`. Supply the assembled
GNG `.rom` separately. Select inserts a coin, Start starts player one,
A fires and B jumps. DIP defaults are DF/FB.

## Current support

GNG is the reference core. Other cores use the same generator. The
`[gamebub]` section of a core's `cfg/macros.def` can set `GAMEBUB_TITLE`,
`GAMEBUB_DIP` and `GAMEBUB_MAX_ROM`. Defaults are the core name, all DIP
bits high and 32 MiB respectively. The target uses a single read-only
ROM file and player-one digital input. There is no settings menu or
save support yet.

The 50 MHz reference feeds a 1200 MHz MMCM VCO. The game and host share
48 MHz. Other clocks are 24 and 96 MHz for JTFRAME, 30 MHz for the
display and 200 MHz for SPI. Video is RGB444 at the core dimensions
and rate. GNG is 256×224 with mono audio on both channels.

One 32 MiB chip is enabled through SdramV0. The SDRAM clock is shifted
135 degrees after the system edge with `JTFRAME_SHIFT=1`. External SDRAM
input and output delays are not yet constrained. Vivado also reports
unconstrained pins on the framework's HDMI audio clock. A passing
timing report leaves the SDRAM interface and gameplay to verify on hardware.
Cores requiring 96 MHz SDRAM, two chips, other clock families or wider
video need further work.

## Simulation

After generation, run the target test from the repository root with
Icarus Verilog installed.

```sh
FRAME=1 modules/jtframe/target/gamebub/ver/test.sh
```

This drives the host interface, reset, controls and four SDRAM banks
with synthetic data. It checks readback through the main CPU ROM slot
at three access times and counts active lines and pixels in a frame.
Omit `FRAME=1` for the shorter checks. The test uses behavioral clocks
and does not boot a game.
