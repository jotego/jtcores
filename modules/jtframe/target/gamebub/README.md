# Game Bub Rev 4

Run the whole build in the same Linux image as CI. From the JTCORES root,
start a shell in the private image listed in [toolchains.json](../../cfg/toolchains.json).

```sh
docker run --rm -it --init --platform linux/amd64 --shm-size=1g \
  -v "$PWD:/jtcores" -w /jtcores \
  andreabogazzi/gamebub-open
```

If the checkout contains a macOS build of `jtframe`, first run
`go build -C modules/jtframe/src/jtframe -o /usr/local/bin/jtframe .`
inside the container. This keeps the host binary intact.

Use the standard commands in that shell or on a Linux host with the
toolchain on PATH.

```sh
source setprj.sh
jtcore gng -t gamebub --nodbg --nolinter
```

The target lives in `modules/jtframe/target/gamebub/`. Edit that directory
for board-specific changes. The contents of `cores/gng/gamebub/` are generated.
The build log is `log/gamebub/jtgng.log`.

The [framework](framework/) is part of JTCORES. Its upstream base is
[gamebub/framework at ea5a519](https://github.com/gamebub/framework/tree/ea5a519d1597132caa181773ce7eb85b52085e50).
Edit the sources here. Each build copies them into the core's build directory.
The framework and HDMI licenses are included with the sources.

## One-time setup

* Initialize the core's regular dependencies. GNG uses `modules/jt12` and its nested JT49.
  System 16B also needs JT7759 and JT8051. Run and Gun needs JT539.
  A recursive submodule checkout covers these dependencies.
* The image includes the Go toolchain and modules, Mill, Scala, Chisel,
  firtool and Edalize dependencies. An existing volume mounted at
  `/root/.cache` hides the bundled caches. As in CI, use `--nolinter`
  when running Verilator separately.

## Compile selected cores

Use the existing **Compile selected cores** workflow with `gamebub` in
the target list. All targets use the same job, `xjtcore.sh`, MRA generation,
`jtutil seed`, and log and release uploads. [toolchains.json](../../cfg/toolchains.json)
specifies the Docker image, report format and optional fixed seed.

The [image recipe](../../devops/gamebub-open.df) extends `jotego/jtcore-base`.
Keep the image private. For authenticated Docker Hub pulls, set the
Actions secret `DOCKERHUB_TOKEN` to a **Repo Read-only** access token and
the repository variable `DOCKERHUB_USERNAME` to its owner's Docker ID.
Only private images use these credentials. The workflow runs on
`ubuntu-latest`. Game Bub initializes dependencies independently so a
missing private submodule only blocks cores that use it.

## Build and install

`jtcore` resolves the usual core and target macros, memory, registers and
source lists. `jtframe files syn` preserves repository paths for HDL, local
headers and timing constraints under `rtl/`. Generated files and memory
images live at the root of `rtl/` so `$readmemh` and `$readmemb` can use
their filenames. The shared build command runs Mill and checks the routed
Vivado timing report before copying the package.
Use `--clean`, `--output`, `--nocopy`, `--skip`, `-d` and
`-u` as for other targets. Quartus seeds, SignalTap, netlist simulation
and JTAG programming are unavailable for this target.

Copy the corresponding folder from `release/gamebub/cores/` to `/cores/`
on the microSD card for firmware 1.1 or later. Keep all files together.
Put each assembled `.rom` together with its matching `.dip` and `.RAM`
files, when generated, in a games folder on the card. Choose the core,
then choose a ROM. Select inserts a coin and Start starts player one.
Press Home to open the menu and pause the game. Closing the menu releases
the pause request when the game regains focus.
The handheld supplies player-one buttons only. Games that need a pointing
device rely on JTFRAME's joystick emulation where enabled.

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

Inside the same container, set `GAMEBUB_TRACE=1` to monitor the Vivado
tree with Linux inotify. No extra privileges are needed.

```sh
GAMEBUB_TRACE=1 jtcore s16b -t gamebub --nolinter
GAMEBUB_TRACE=1 jtcore rungun -t gamebub --nolinter
python3 "$JTFRAME/target/gamebub/vivado_trace.py" --report \
  /opt/Xilinx/2025.2 log/gamebub/usage \
  log/gamebub/jts16b-vivado log/gamebub/jtrungun-vivado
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

* `.dip` holds one to four bytes as ASCII hexadecimal digits. The loader
  uses the byte count from `FileWriteEnd` and ignores unused characters
  in the final word. If the firmware only transfers complete words,
  prefix a two- or six-digit file with `ff` on the card.
  If absent, the switches use the MRA defaults for the set matching the core name or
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
Rev B set. The Golden Axe set 6 US ROM includes its 8751 dump.
Run and Gun EAA uses the MRA startup patch. Persistent saves are unavailable.

GNG outputs 256×224 and System 16B outputs 320×224, both with mono audio
on both channels. Riders and Out Run output 320×224 with stereo audio.
For Run and Gun the target samples 360 of the 416 active pixels per line
across the full width for the 2× handheld scaler. Run and Gun uses RGB333
to leave room for game memory. The other cores use RGB444.

## Display scaling

The **Scaling** setting applies to the game image on both the built-in LCD
and 720×480 HDMI. A change takes effect during vertical blanking. The
overlay retains its own scaling. The menu uses bit 0 of host register
`0x00001004`, described in `settings.json`.

- **AR Corrected** (default, 0) fits the aspect ratio given by
  `JTFRAME_ARX` and `JTFRAME_ARY` inside 720×480. For example, 4:3 fills
  640×480 and 5:4 fills 600×480. Sampling uses nearest neighbour.
- **Integer** (1) doubles both dimensions when the entire image fits.
  Otherwise it displays the source at 1×. Both modes center the image.

| Core | Framebuffer | AR Corrected (4:3) | Integer |
| --- | --- | --- | --- |
| GNG | 256×224 | 640×480 | 512×448 |
| DD | 256×240 | 640×480 | 512×480 |
| CPS1 | 384×224 | 640×480 | 384×224 |

The source size comes from `JTFRAME_WIDTH` and `JTFRAME_HEIGHT`.
With `GAMEBUB_WIDE` the adapter stores 360 samples per line, so the
scaler uses 360 for the framebuffer stride. The Rev 4 LCD uses the
panel offset to locate its 720 visible columns within the 800-column raster.
The two modes share the selected framebuffer and require no extra frame.

## Line framebuffer

`JTFRAME_LF_BUFFER` connects the game renderer to the [SRAM adapter](hdl/jtframe_gamebub_lf.sv).
The 512 KiB SRAM holds two 512×256 pages of 16-bit pixels. Normally the
renderer writes one page while the mixer reads the other. The pages swap
at vertical sync. With `fb_keep` asserted, both use page zero and pixels
equal to `JTFRAME_LFBUF_CLR` (default zero) leave the stored pixel intact.

The adapter reads once and writes at most once per pixel period. It copies
a finished line by following `game_hdump` until the starting address recurs.
Each address must occur once per scanline, including during blanking. This
preserves the wrapped prefetch at column 511 in Gals and the 112–511 raster
in Out Run. Like MiSTer, the line buffer updates `ln_pxl` mid-pixel so the
mixer sees the new value at the next `pxl_cen`. The adapter uses 9 horizontal
and 8 vertical address bits without zoom. It supports `JTFRAME_PXLCLK=6`
in either clock mode and `JTFRAME_PXLCLK=8` with `JTFRAME_SDRAM96`.

## Display framebuffer

The LCD and HDMI share two framebuffers in BRAM by default. When SRAM
is free, use `jtcore gng -t gamebub -d GAMEBUB_FB_SRAM` to move both pages
to SRAM. The controller still uses BRAM for queued writes and one scanline.

The core developer assigns the [Rev 4 SRAM](https://docs.gamebub.net/developing-cores/reference-interfaces/).
The display controller takes the whole port. Each pixel uses one 16-bit
word, with up to 131,072 pixels per frame. Cores using `JTFRAME_LF_BUFFER`
already use that port, so keep their display framebuffer in BRAM.
The build does not arbitrate, check ownership or switch modes.

[JTCore.scala.in](JTCore.scala.in) passes the storage choice to `VideoV0`.
[HandheldTop](framework/src/main/scala/platform/handheld/HandheldTop.scala)
uses it to instantiate the [framebuffer](framework/src/main/scala/platform/handheld/Framebuffer.scala).
The scaler supplies a source pixel address and a read enable advanced by
`framebuffer.latency` plus the filter delay. Reads take three display
clocks in BRAM and four in SRAM.
The [SRAM controller](hdl/jtframe_gamebub_fb.sv) replays consecutive
lines with the same starting address from a local row. It drains a
1,024-entry write FIFO during blanking and repeated lines. Check this
bandwidth when changing scaling or pixel rates. The video input cannot
stall when the FIFO fills. The overlay stays on-chip.

## Clocks

[cfg/files.yaml](cfg/files.yaml) selects one fixed `hdl/pllNNNN/pll.sv`
using the standard `JTFRAME_PLL` macro (default `jtframe_pll6000`).
Each module supplies the dividers for one [MMCM](hdl/jtframe_gamebub_mmcm.sv)
driven by the 50 MHz reference. `JTFRAME_SDRAM96` selects the fast system
clock. The 6000 and 6671 families change VCO settings in fast mode to
keep the SDRAM divider integral. The other families share a VCO across
both modes. Each bitstream contains only the selected configuration.

| PLL | Normal system MHz | Fast system MHz |
| --- | ---: | ---: |
| [5000](hdl/pll5000/pll.sv) | 40.000000 | 80.000000 |
| [6000](hdl/pll6000/pll.sv) | 48.000000 | 96.022727 |
| [6048](hdl/pll6048/pll.sv) | 48.379630 | 96.759259 |
| [6125](hdl/pll6125/pll.sv) | 48.995536 | 97.991071 |
| [6144](hdl/pll6144/pll.sv) | 49.147727 | 98.295455 |
| [6293](hdl/pll6293/pll.sv) | 50.347222 | 100.694444 |
| [6443](hdl/pll6443/pll.sv) | 51.562500 | 103.125000 |
| [6671](hdl/pll6671/pll.sv) | 53.365385 | 106.770833 |
| [7000](hdl/pll7000/pll.sv) | 55.989583 | 111.979167 |
| [7159](hdl/pll7159/pll.sv) | 57.291667 | 114.583333 |

Keep the [Go clock declarations](../../src/jtframe/macros/gamebub.go)
in sync with the modules. They provide `JTFRAME_MCLK` for JTFRAME clock
enables and the system, display and SPI frequencies for `ClocksV0`.
The video frame period still comes from `JTFRAME_RATE`. Cores without
`JTFRAME_PXLCLK` supply their own pixel enables.
`TestGamebubPLLs` checks source selection in both modes. With Icarus
Verilog installed it also compares the MMCM parameters to those declarations.

### SDRAM

The shared `jtframe_board` keeps its normal four-bank interface.
[Target defaults](target.def) select [jtframe_gamebub_sdram](hdl/jtframe_gamebub_sdram.sv)
through `JTFRAME_SDRAM_CONTROLLER`. Other targets default to `jtframe_sdram64`.
Cores with `sdram.cache-lanes` in `mem.yaml` still use the shared burst
controller, which drives only chip 0 on Game Bub.

The bank controller uses both 32 MiB chips. Each chip has four 8 MiB
physical banks. The logical bank size is 8 MiB by default and 16 MiB
with `JTFRAME_SDRAM_LARGE`. Downloads and gameplay share this mapping.

| Logical bank | Chip | Physical banks |
| --- | --- | --- |
| BA0 | 0 | 0, 1 |
| BA1 | 0 | 2, 3 |
| BA2 | 1 | 0, 1 |
| BA3 | 1 | 2, 3 |

Bank assignment is fixed. When multiple commands are ready the controller
gives BA0 the highest priority, followed by BA1, BA2 and BA3. A bank
waiting for the data bus leaves command slots free for row preparation.

Each chip uses the longest read required by its pair of logical banks
and the 32-bit programming port. A 64-bit `JTFRAME_BA*_LEN` in a pair
selects a four-word burst (BL4) for that chip. Otherwise it uses two
words (BL2). Writes take a single word. Each logical bank returns its
requested length, while the data bus stays reserved for the whole
physical burst. When laying out a core, group banks with similar read
lengths on the same chip if their priorities allow it.

Word address bit 9 alternates between the two physical banks every 1 KiB.
Bits 8–0 select a column and the remaining high bits select a row. The
controller tracks eight open rows and can prepare a pending request during
another bank's data burst. The chips share a 16-bit bus. An extra idle
cycle separates read bursts driven by different chips. Initialization and
refresh go to both devices. Auto-precharge applies to the selected bank.

After initialization each JTFRAME refresh pulse queues nine refresh commands.
The controller uses idle slots and checks for requests after each command.
Under continuous traffic it stops granting requests after 63 deferred clocks,
waits for outstanding bank operations to finish, then issues one refresh.
If any rows are open it precharges both chips first. The eight power-up
refreshes still run consecutively.

The host loads ROMs starting at `0x10000000`. `JTFRAME_SDRAM_LARGE` extends the
ROM window to 64 MiB and moves the optional EEPROM file from `0x12000000`
to `0x16000000`. DIP switches stay at `0x14000000`. Keep `files.json`
and the bitstream from the same build together.

The controller converts the [Winbond W9825G6KH-6 timing limits](https://s3.amazonaws.com/snapeda/datasheet/W9825G6KH-6I_Winbond_Electronics.pdf#page=15)
to cycles at synthesis time using `JTFRAME_MCLK` from the selected PLL.
It rounds each delay up to a whole clock, including the 200 µs power-up
wait. The 15 ns tRCD and tRP delays take one clock through 66,666,666 Hz
and two starting at 66,666,667 Hz. `JTFRAME_SDRAM96` selects the clock
and DQ sampling path independently of that calculation.

| Minimum delay in clocks | 40 MHz | 48 MHz | 80 MHz | 96.023 MHz | 114.583 MHz |
| --- | ---: | ---: | ---: | ---: | ---: |
| ACT to READ/WRITE (tRCD) and PRE to ACT (tRP), 15 ns | 1 | 1 | 2 | 2 | 2 |
| ACT to PRE (tRAS), 42 ns | 2 | 3 | 4 | 5 | 5 |
| Same-bank ACT to ACT or REF to REF (tRC), 60 ns | 3 | 3 | 5 | 6 | 7 |

The controller keeps each row open for at least the larger of tRAS and
tRC minus tRP, in cycles. The chip specifies tRRD, tWR and tRSC directly
as two clocks each. All current PLLs use CAS 2, which requires a period
of at least 7.5 ns. A faster PLL would need CAS 3 and a review of the
read pipeline and DQ sampling phase.

The default SDRAM phase is 135 degrees with `JTFRAME_SHIFT=1`. Fast pll6000 uses 130.909 degrees.
Fast mode captures DQ on the falling system edge and registers it on the next
rising edge. In normal mode the standard controller supplies read data directly.
The burst path adds one register in normal mode to align the first word with
`burst_dst`.

[Vivado synthesis](framework/verilog/handheld/synthesis.tcl) uses automatic
gated-clock conversion. This lets Vivado map clock gates such as the HuC6280
sound clock to register enables. External SDRAM and SRAM input and output
delays are still unconstrained. Verify memory and gameplay on hardware.
Vivado uses XDC. The generator reports omitted Quartus SDC files.

## Simulation

### Internal LCD

Use the normal verification directory and assembled ROM. For example, with
`rom/rungun.rom` and `rom/RUNGUN.RAM` in place, run from the project root.

```sh
source setprj.sh
cd cores/rungun/ver/rungun
jtsim -gamebub -video 4
```

The first run uses the bundled Mill launcher to elaborate the Rev 4
`HandheldTop` and the selected core's `JTCore.scala`. It needs the same
Chisel dependencies as the hardware build. Compilation and execution use
Verilator with timing support (tested with 5.050), a C++ compiler and
ImageMagick `convert` for PNG output. Vivado is unnecessary.

If Mill and Verilator are in separate containers, run
`make -f "$JTFRAME/target/gamebub/ver/sim.mk" SYSNAME=rungun chisel`
in the Game Bub image from the same verification directory first. Then run
`jtsim` in the simulator image with the same checkout mounted. Use the same
definitions in both steps, for example `ALLMACROS=GAMEBUB_FB_SRAM` with
Make and `-d GAMEBUB_FB_SRAM` with `jtsim`. The generated RTL is cached
under `obj_dir/gamebub` while the Scala and build inputs match.

Each environment needs a current `jtframe` executable. For an offline
ARM64 Linux simulator with an older Go toolchain, build it on the host
from the repository root and put the output directory first on the
container's `PATH`.

```sh
CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -C modules/jtframe/src/jtframe \
    -o "$PWD/cores/rungun/ver/rungun/obj_dir/tools/jtframe" .
```

* `-video N` saves N complete panel scans in `frames/frame_00001.png`
  onwards. Each PNG shows the visible 720×480 area of the rotated 800×480
  raster. The log identifies the framebuffer page and source frame. Source
  zero means the page has no completed game frame yet.
* `-time N` runs for N milliseconds after the host starts the game.
  Even a short run transfers the entire ROM. The simulation also loads
  `nvram.bin` or the matching RAM file when the core has EEPROM. It uses
  the normal `jtsim` DIP value, including `-dipsw` overrides.
* A `.cab` file can drive player one directions, buttons 1–3, coin and
  start. Inputs advance at arcade frame boundaries. Without a frame limit,
  a cabinet run stops at the end of the script.
* `-w N` starts `test.vcd` after N LCD scans. Use `-deep N` for the
  complete hierarchy. Waveforms grow quickly. Scene restore and
  `-skipROM` are unavailable on this path.

The testbench uses the release RTL, including `jtframe_board`, the target's
fixed PLL configuration, video adapter, framebuffer, scaler, overlay and
ILI9806E driver. The host replaces the QSPI transport at the framework's
memory bus. It uses the framework register map and HostV0 commands for
download, focus and start. Physical SPI, HDMI serialization, FPGA routing
delays, jitter and PCB delays are outside this model.

Both [W9825G6KH-6](https://docs.rs-online.com/eb6b/0900766b817040a8.pdf#page=15)
devices share DQ and have separate CS and CKE. JTFRAME's SDRAM model
decodes the mode register and bursts using the Winbond timing profile.
The [IS61WV25616BLL-10](https://www.issi.com/WW/pdf/61-64WV25616.pdf#page=9)
model checks byte writes and bus turnaround. Run and Gun uses it for the
line framebuffer. Other cores can use it for the display framebuffer.
The MMCM and XPM models are behavioral. Hardware timing still needs
post-route and board checks.

Use `-args "-GACCESS=3.0"` to exercise the early SDRAM data transition
instead of the default 6 ns access time. Run
`make -f "$JTFRAME/target/gamebub/ver/sim.mk" memory` with Icarus Verilog
in the verification directory for the ROM-free memory tests. The `sdram`
target exercises all four BL2/BL4 pairs at the fastest normal and fast
clocks and on both sides of the 15 ns threshold. The tests check bank priority, command
spacing, chip turnaround, row reuse, auto-precharge, refresh, byte masks
and 16/32/64-bit reads.

### Component tests

To check pixel addresses and borders for both outputs and modes, compile
the generated scaler with [scaler_tb.sv](ver/scaler_tb.sv). For a 384×224
CPS1 build with 4:3 and BRAM, set `GEN` to the generated RTL directory
and run from the repository root.

```sh
iverilog -g2012 -DSYNTHESIS -s scaler_tb -o /tmp/gamebub-scaler.vvp \
    "$GEN/GameBubScaler.sv" modules/jtframe/target/gamebub/ver/scaler_tb.sv
vvp /tmp/gamebub-scaler.vvp
```

Set `-Pscaler_tb.LATENCY=4` for SRAM. Override `WIDTH`, `HEIGHT`, `ARX`
and `ARY` the same way for other source sizes and aspect ratios.

After generating GNG, run the target test from the repository root with
Icarus Verilog installed.

```sh
FRAME=1 modules/jtframe/target/gamebub/ver/test.sh
```

This tests the host interface, reset, Halt and restart, controls and four SDRAM banks
with synthetic data. It checks readback through the main CPU ROM slot
at three access times and counts active lines and pixels in a frame.
Omit `FRAME=1` for the shorter checks. The test uses behavioral clocks
and does not boot a game.

With `GAMEBUB_FB_SRAM` enabled, the same command also checks the display
controller against a 12 ns SRAM model. It exercises rotated LCD and HDMI
scanout, concurrent pixel writes, bus turnaround and host reads.

For CPS2, build the core and run the test against its generated RTL.

```sh
jtcore cps2 -t gamebub --nodbg --nolinter
modules/jtframe/target/gamebub/ver/test.sh "$JTROOT/cores/cps2/gamebub"
```

The test writes synthetic graphics and EEPROM data through the host.
It drives both object readers directly to check BA2 and BA3 on chip 1,
both halves of each 16 MiB bank, 1 KiB interleaving and readback after refresh
at three SDRAM access times. Icarus uses J68 in place of fx68k for this test. It does not boot a game.

After generating Gals, Out Run or Run and Gun, test the line framebuffer
with the corresponding build directory.

```sh
modules/jtframe/target/gamebub/ver/test.sh "$JTROOT/cores/rungun/gamebub"
```

This checks SRAM writes and all active pixels with a synthetic renderer
and a 12 ns SRAM model. The Gals test also checks sparse writes when
entering and leaving `fb_keep` mode.
