# Game Bub Rev 4

This experimental target currently supports GNG. It uses the official
[Game Bub framework](https://github.com/gamebub/framework/tree/ea5a519d1597132caa181773ce7eb85b52085e50)
unchanged. The project generator verifies the pinned sources and stages the
JTFRAME file list, generated memory wrapper and macro definitions under
`cores/gng/gamebub/rtl`. Regeneration replaces that directory.

## Build the standalone project on Linux

Run these commands from the directory containing `build.mill` and `framework/`.
Use Vivado 2023.2 or newer with Artix-7 support, Python 3.12+, make and curl.
Mill fetches its own tools on the first run.

```sh
vivado -version
./build.sh
```

This runs `./mill root.buildCore --target gamebub_rev4` and packages the
result in `cores/JTFRAME.GNG/`. Check implementation timing, resource use
and unconstrained paths in `build/JTCore-gamebub_rev4/` before hardware tests.
The first build needs particular attention to external SDRAM I/O timing.
There are no board-specific input/output delay constraints in this first profile.

Copy the package under `/cores/` on a Game Bub firmware 1.1+ microSD.
Select an assembled GNG `.rom` produced by `jtframe mra2rom` from the
corresponding MRA and arcade set. The bundle contains no ROM data.
Select inserts a coin, Start starts player one, A fires and B jumps.
DIP defaults are DF/FB. There is no settings menu or save support yet.

## Generate from JTCORES

Initialize JT12 and its nested JT49 at the revisions specified by the checkout.
From the repository root in a configured JTFRAME shell with Go, Python 3.12+
and authenticated `gh`, run

```sh
jtcore gng -t gamebub
```

With Vivado on PATH this builds and packages under `release/gamebub/cores/`.
Without it the command only generates the standalone project. Set
`GAMEBUB_GENERATE_ONLY=1` to always stop after generation. The first run uses
`gh api` to obtain the pinned framework. To work offline, set
`GAMEBUB_FRAMEWORK` to an unmodified local copy before generating.
Keep edits in `modules/jtframe/target/gamebub/` and regenerate.

## Verification

Run the following after project generation with Icarus Verilog installed.

```sh
modules/jtframe/target/gamebub/ver/test.sh
FRAME=1 modules/jtframe/target/gamebub/ver/test.sh
```

The test drives HostV0 against the generated game, exercises four SDRAM
banks, and reads back through the main CPU ROM slot using the JTFRAME
SDRAM model. The longer run also counts active pixels and lines. The test
supplies behavioral clocks and synthetic data. It does not boot a game.
To elaborate the official Chisel binding separately, run inside the project

```sh
./mill root.runMain platform.handheld.HandheldTop JTCore 4 --target-dir=generated
```

## Current hardware profile

The 50 MHz reference feeds a 1200 MHz MMCM VCO. The game and host share
48 MHz. The other clocks are 24 and 96 MHz for JTFRAME, 30 MHz for the
display and 200 MHz for SPI. Video is native 256×224 RGB444 with scaling
by the official framework. GNG mono audio drives both channels.

One 32 MiB chip is enabled through SdramV0. The SDRAM clock leads the
next system edge by 13 ns (135 degrees after the preceding edge) with
`JTFRAME_SHIFT=1`. The timing choice has been checked against a behavioral
model only. Cores requiring 96 MHz SDRAM, two chips, other clock families
or wider video need additional profiles and hardware validation.
