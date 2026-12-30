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

## HDMI timing

Standard is the default and uses the board's existing 720×480 HDMI timing.
Cores with a qualified source raster also offer **HDMI Timing → Native**.
Native matches the core's frame cadence using its full raster, including
blanking. The line buffers read two HDMI lines per source line.

Set `GAMEBUB_HDMI_SOURCE_HTOTAL`, `GAMEBUB_HDMI_SOURCE_VTOTAL`,
`GAMEBUB_HDMI_SOURCE_MCLK` (Hz) and `GAMEBUB_HDMI_SOURCE_DIV` in the core's
`[gamebub]` section. JTFRAME derives the HDMI totals from these values. If the
stock HDMI clock cannot match the source line rate, set both
`GAMEBUB_HDMI_NATIVE_HTOTAL` and `GAMEBUB_HDMI_NATIVE_SERIAL_DIV`. JTFRAME derives
and validates the paired pixel and serializer clocks for the Native MMCM.
For example, Double Dragon uses the stock HDMI clock at 865×544 total pixels
and lines, while CPS2 uses the Native MMCM at 864×524.

Cores without a profile or using a different source clock expose Standard
only. Set `GAMEBUB_HDMI_STANDARD_ONLY` to explicitly disable Native, as for
Run and Gun. Display compatibility depends on the sink and should be checked
on hardware for each new profile.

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

The [IS61WV25616BLL-10](https://www.issi.com/WW/pdf/61-64WV25616.pdf)
can start driving DQ immediately when OE falls. At phase 0 the FPGA
releases DQ and puts the read address on the bus. OE falls at phase 1.
The adapter still samples at phase 2 (normal) or 4 (fast), then waits
two clocks before driving write data.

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

The [SDRAM controller guide](Game-Bub-SDRAM-Controllers.pdf) compares the
two memory layouts, gameplay benchmarks and FPGA resource costs.

[JTFRAME](../../src/jtframe/macros/gamebub.go) selects the controller at
compile time through `JTFRAME_SDRAM_CONTROLLER`. Both bank controllers
use the usual four-bank interface, with BA0 first, then BA1, BA2 and BA3.
No core-specific definitions or ROM changes are required.

| Core memory configuration | Controller |
| --- | --- |
| 32 MiB with a generated bank map | [Mirror](hdl/jtframe_gamebub_sdram_mirror.sv) |
| `JTFRAME_SDRAM_LARGE` (64 MiB) or a handwritten map | [Interleave](hdl/jtframe_gamebub_sdram_interleave.sv) |
| `sdram.cache-lanes` | Shared burst controller on chip 0 |

Use `-d GAMEBUB_SDRAM_INTERLEAVE` with `jtcore` or `jtsim` to compare
a 32 MiB core with the interleaved layout. The ROM and bank files are
identical for both builds.

#### Mirrored ROM

Each chip has one 8 MiB physical bank per logical bank. A programming
write to ROM selects both chips with the same bank, row and column.
A read selects just one chip. Each bank can keep two different rows open,
even when both rows have the same parity. The controller prefers a row
hit, then an empty bank, then the less recently used copy. Both chips use
BL4 if any bank needs a 64-bit read, otherwise BL2.

The [memory generator](../../src/jtframe/mem/gamebub.go) decodes writable
ranges from the active `rw: true` SDRAM buses in `mem.yaml`. All access
to these words goes to chip 0, including programming, byte writes and
read-only aliases such as Out Run's tile maps. The corresponding space
on chip 1 stays reserved. If a range cannot be resolved at build time,
the entire logical bank uses chip 0.

Each refresh pulse queues nine refreshes per chip. Chip 1 starts half a
JTFRAME refresh period later. The controller waits for idle slots and
parks one chip at a time, forcing a drain after 31 deferred clocks.
During recovery the other chip can serve ROM reads. RAM requests must
wait for chip 0 if it is refreshing. The two chips still share the same
command bus and 16-bit data bus.

#### Interleaved banks

The logical bank size is 8 MiB by default and 16 MiB with
`JTFRAME_SDRAM_LARGE`. Downloads and gameplay share this mapping.

| Logical bank | Chip | Physical banks |
| --- | --- | --- |
| BA0 | 0 | 0, 1 |
| BA1 | 0 | 2, 3 |
| BA2 | 1 | 0, 1 |
| BA3 | 1 | 2, 3 |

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

#### Host and memory timing

The host loads ROMs starting at `0x10000000`. `JTFRAME_SDRAM_LARGE` extends the
ROM window to 64 MiB and moves the optional EEPROM file from `0x12000000`
to `0x16000000`. DIP switches stay at `0x14000000`. Keep `files.json`
and the bitstream from the same build together.

Both controllers convert the [Winbond W9825G6KH-6 timing limits](https://s3.amazonaws.com/snapeda/datasheet/W9825G6KH-6I_Winbond_Electronics.pdf#page=15)
to cycles at synthesis time using `JTFRAME_MCLK` from the selected PLL.
Each rounds the delay up to a whole clock, including the 200 µs power-up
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
sound clock to register enables. External SDRAM delays remain unconstrained.
Vivado uses XDC. The generator reports omitted Quartus SDC files.

The asynchronous SRAM has no external clock. The [line buffer](syn/sram_lf.xdc)
and [display](syn/sram_fb.xdc) constraints limit the FPGA portions of the
read and write paths, including the DQ tristate controls. They assume
0.5 ns per PCB leg. The line buffer reserves 0.75 ns for clock skew
and uncertainty, and the display reserves at least 1 ns. These are
design allowances. Verify them against routed clocks and board delays.
The datapath limits check maximum delays. The controller phases and
pin tests cover write setup, data hold and the handoff between drivers.

## Simulation

### Arcade core and memory

Run the standard Verilator simulation in the game's verification directory.
For example, with `rom/gng.rom` in place, run from the project root.

```sh
source setprj.sh
cd cores/gng/ver/gng
jtsim -gamebub -load -video 4
```

Frames come directly from the arcade core. This path skips Mill, the host
bus, display framebuffers, LCD and HDMI. Use `-load` when changing the ROM
or its layout. The first run without cached banks loads the ROM through
the controller. Subsequent runs reuse the four standard `sdram_bank*.bin`
files. Their logical layout is independent of the chip wiring.

The banked path runs the same controller selected for synthesis
against [two W9825G6KH-6 models](ver/gamebub_sdram.h). Each device decodes
its own chip select, mode register, row commands, bursts and byte masks.
The models share DQ. They check command spacing in memory clocks at the
selected PLL frequency and monitor refresh. The input pipeline accounts
for the different DQ sampling edges in normal and fast mode. Cores using
`JTFRAME_SDRAM_CACHE` keep the standard single-chip burst path.

For `JTFRAME_LF_BUFFER`, [the line framebuffer](hdl/jtframe_gamebub_lf.sv)
uses a [256K × 16 SRAM model](ver/gamebub_lf_sim.sv) on its own bus.
It checks for an idle clock whenever DQ changes direction.
The fast models resolve whole clocks. They cannot verify pin setup and
hold margins or PCB delays.

### Memory tests

Run the ROM-free memory tests from the same directory with Icarus Verilog
and a C++17 compiler.

```sh
make -f "$JTFRAME/target/gamebub/ver/sim.mk" memory
```

The `model` target tests mirrored and interleaved bank files,
masked writes, adjacent reads, independent burst lengths and the 15 ns
threshold. The `sdram` target tests both controllers at the pins with all four
BL2/BL4 pairs, with and without auto-precharge. It checks ROM broadcast,
RAM ownership, two open rows, staggered refresh and read turnaround.
The clock sweep covers 40 to 114.583 MHz and both sides of the threshold. The full `memory` target
also tests SDRAM access times of 3 and 6 ns and the IS61WV25616BLL-10
SRAM model's byte masks and bus turnaround.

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

With `GAMEBUB_FB_SRAM` enabled, the same command first checks the display
controller against the [ISSI pin model](ver/is61wv25616.sv). It exercises
rotated LCD and HDMI scanout, concurrent pixel writes, bus turnaround
and host reads. The subsequent GNG host test expects interleaved SDRAM.
Use `-d GAMEBUB_SDRAM_INTERLEAVE` for that test.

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
and the same ISSI pin model. Both adapter tests include unequal FPGA
pin delays and propagation in both directions. The Gals test also
checks sparse writes when entering and leaving `fb_keep` mode.
