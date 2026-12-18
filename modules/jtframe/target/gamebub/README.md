# Game Bub Rev 4

Build from a JTCORES checkout using the standard commands.

```sh
source setprj.sh
jtcore gng -t gamebub
```

The target lives in `modules/jtframe/target/gamebub/`. Edit that directory
for board-specific changes. The contents of `cores/gng/gamebub/` are generated.
The build log is `log/gamebub/jtgng.log`.

## One-time setup

* Initialize the pinned [Game Bub framework](https://github.com/gamebub/framework)
  submodule at `modules/jtframe/target/gamebub/framework` and the core's
  regular dependencies. GNG uses `modules/jt12` and its nested JT49.
  System 16B also needs JT7759 and JT8051. Run and Gun needs JT539.
  A recursive submodule checkout covers these dependencies.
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

## Compile selected cores

Use the existing **Compile selected cores** workflow with `gamebub` in
the target list. All targets use the same job, `xjtcore.sh`, MRA generation,
`jtutil seed`, and log and release uploads. [toolchains.json](../../cfg/toolchains.json)
specifies the Docker image, report format and optional fixed seed.

The runner needs access to the CI image. To build it locally, follow the
[installation instructions](../../../../docker/gamebub/README.md) to create
`gamebub-build:2025.2` and `gamebub-vivado:2025.2`. From the repository
root, run the following command on a licensed Linux amd64 Docker host.

```sh
docker buildx build --platform linux/amd64 --build-context jtframe=modules/jtframe \
  -f modules/jtframe/devops/jtcore25vivado.df -t andreabogazzi/gamebub-open \
  --load modules/jtframe/devops
```

The CI image starts from the clean runtime and copies the installed tools
using [the tested exclusions](../../devops/jtcore25vivado-omit.txt).
The list is specific to the 2025.2 Artix-7 RTL build. Repeat the file trace
and test the resulting bitstreams before updating the tool version.

Keep images containing Vivado private and check the applicable AMD license
before transferring them. For authenticated Docker Hub pulls, set the
Actions secret `DOCKERHUB_TOKEN` to a **Repo Read-only** access token and
the repository variable `DOCKERHUB_USERNAME` to its owner's Docker ID.
The login applies to all targets and is skipped when the variable is unset.
The workflow defaults to `ubuntu-latest`. To use a runner with preinstalled
images, set the repository variable `JTCORE_RUNNER` to its label.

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
Put each assembled `.rom` together with its matching `.dip` and `.RAM`
files, when generated, in a games folder on the card. Choose the core,
then choose a ROM. Select inserts a coin and Start starts player one.
Only the player-one controls are wired.

| Build | Core folder | ROM | Controls |
| --- | --- | --- | --- |
| `jtcore gng -t gamebub` | `JTFRAME.GNG` | `gng.rom` | A fires, B jumps |
| `jtcore riders -t gamebub` | `JTFRAME.RIDERS` | `ssriders.rom` | A shoots, B jumps |
| `jtcore outrun -t gamebub` | `JTFRAME.OUTRUN` | `outrun.rom` | Left/right steer, A accelerates, B brakes, X toggles gear |
| `jtcore s16b -t gamebub` | `JTFRAME.S16B` | `goldnaxe.rom` | A attacks, B jumps, X uses magic |
| `jtcore rungun -t gamebub` | `JTFRAME.RUNGUN` | `rungun.rom` | A shoots/jumps, B passes/steals, X selects |

The standard MRA command produces these files in `rom/`. Use `--path`
to select a directory of MAME ZIPs outside `~/.mame/roms`.

```sh
jtframe mra gng --setname gng --skipPocket
jtframe mra riders --setname ssriders --skipPocket
jtframe mra outrun --setname outrun --skipPocket
jtframe mra s16b --setname goldnaxe --skipPocket
jtframe mra rungun --setname rungun --skipPocket
```

## Trace Vivado file use

Set `GAMEBUB_TRACE=1` to run the standard build in the local Docker image
with Linux inotify monitoring the installed Vivado tree. This also selects
Docker on hosts with Vivado on PATH. No extra privileges are needed.

```sh
GAMEBUB_TRACE=1 jtcore s16b -t gamebub
GAMEBUB_TRACE=1 jtcore rungun -t gamebub
docker run --rm --pull=never --platform linux/amd64 \
  -v "$PWD/modules/jtframe/target/gamebub/vivado_trace.py:/trace.py:ro" \
  -v "$PWD/log/gamebub:/logs" gamebub-vivado:2025.2 \
  python3 /trace.py --report /opt/Xilinx/2025.2 /logs/usage \
  /logs/jts16b-vivado /logs/jtrungun-vivado
```

Each `log/gamebub/<core>-vivado/files.tsv` records the first observed open
of each regular file, including child processes. A traced rebuild replaces
that core's trace. The `exit` file records Mill's exit code. Check the
`jtcore` result separately for timing. Missing watches and queue overflow
fail tracing. Only combine completed traces from the same image.

The report ranks regular files by size in `usage/opened.tsv` and
`usage/unopened.tsv`. Sizes exclude directories, symlinks, the base image
and Docker's compressed copy. Unopened files are candidates for testing.
The trace misses existence checks, directory listings and untested flows.
Verify any reduced installation with fresh builds before replacing an image.

## One core, multiple games

A single build serves the games supported by its hardware. The standard
`jtframe mra` command can generate all sets by omitting `--setname`.
Game Bub uses [dependent files](https://docs.gamebub.net/developing-cores/reference-metadata/)
in `files.json` to look up the selected ROM's configuration. For example,
selecting `goldnaxe.rom` loads `goldnaxe.dip`, and selecting `ssriders.rom`
loads `SSRIDERS.RAM` on the case-insensitive SD card. Keep the matching
basename when renaming files. The device reads the assembled files directly.
The MRA XML stays on the build machine.

* `.dip` holds the switch value as four or eight hexadecimal digits.
  Regenerate older two- or six-digit files with `jtframe mra` before
  copying them. The host transfers complete 32-bit words. If absent, the
  switches use the MRA defaults for the set matching the core name or
  the sole main set. With neither, all switches start high. An explicit
  `-d GAMEBUB_DIP=...` fixes the value and disables loading `.dip`.
* `.RAM` initializes EEPROM. Include it for games such as Sunset Riders
  and Run and Gun that need it for correct startup. The firmware reads
  this file once and does not save changes back to it.

`jtframe files syn` derives the supported file sizes from the core's
`cfg/mame2mra.toml`, resolved macros and MAME XML. It measures the largest
base ROM layout across the release sets, including padding and headers.
The bus ranges in `mem.yaml` describe runtime memory and can differ from
the file size. The menu uses the core name if several main games share
the core and none matches its name.

## Current support

The table shows example ROMs. Availability in MRA does not guarantee
hardware support. The Riders build omits the TMNT2 sprite hardware
and Golfing Greats PSAC. Out Run uses the unencrypted sitdown/upright
Rev B set and the core's internal sprite line buffer. The Golden Axe
set 6 US ROM includes its 8751 dump. Run and Gun EAA uses the MRA
startup patch. Persistent saves are unavailable.

The 50 MHz reference drives the MMCM. GNG and Riders share a 48 MHz
system clock, 30 MHz display and 171.429 MHz SPI.
Out Run and System 16B use the pll6293
profile with a 50.3125 MHz system clock, 29.596 MHz display and
167.708 MHz SPI. Run and Gun uses a 96.023 MHz system clock, 29.340 MHz
display and 176.042 MHz SPI.

GNG outputs 256×224 and System 16B outputs 320×224, both with mono audio
on both channels. Riders and Out Run output 320×224 with stereo audio.
Run and Gun uses the 512 KiB external SRAM for two 512×256 pages of
16-bit pixels. The adapter reads once and writes up to twice per pixel
period. It samples 360 of the 416 active pixels per line across the full
width for the 2× handheld scaler. Run and Gun uses RGB333 to leave room for
game memory. The other cores use RGB444. `GAMEBUB_TDP18` selects Artix-7
true dual-port block RAM for small 16-bit memories such as the JT539
channel registers during synthesis.

One 32 MiB chip is enabled through SdramV0. The SDRAM clock is shifted
135 degrees after the system edge with `JTFRAME_SHIFT=1` at 48 and 50.3125 MHz.
The 96 MHz profile uses a 130.909 degree shift and samples data on the
falling system edge. External SDRAM and SRAM input and output delays
are not yet constrained. Vivado also reports
unconstrained pins on the framework's HDMI audio clock. A passing
timing report leaves external memory and gameplay to verify on hardware.
Vivado uses XDC. The generator reports omitted Quartus SDC files.
Cores requiring two chips or other clock families need further work.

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

After generating Run and Gun, test the external SRAM adapter with

```sh
modules/jtframe/target/gamebub/ver/test.sh "$JTROOT/cores/rungun/gamebub"
```

This checks write timing and scanout with a synthetic renderer and a
12 ns SRAM model. It compares all 416×224 active pixels of a frame.
When `XILINX_VIVADO` is set, the same command also checks both ports
and byte writes against the installed RAMB18E1 simulation model.
