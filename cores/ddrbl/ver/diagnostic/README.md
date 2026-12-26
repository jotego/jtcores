# Double Dribble A6 audio diagnostic

This standalone MC6809E program repeatedly plays one VLM5030 phrase from
the original E7 ROM. It can also isolate YM2203 tones while holding the VLM in reset.
It uses no stack or shared RAM and does not report a successful sound ROM
self-test to the game. The other CPUs can remain at their boot checks.
The game screen is not a diagnostic indicator.

## Build and verify

Source `setprj.sh` at the repository root and change to
`cores/ddrbl/ver/diagnostic`. Building only requires Macro Assembler AS
(`asl`, `p2bin`) and standard Linux tools.

```sh
./build.sh
./sim.sh
./sim.sh 4
./sim.sh ym
./sim.sh all
```

The optional Verilator test runs the core's sound subsystem with direct
ROM inputs. It uses the original E7 from `$MAME_ROMS/ddribble.zip` or
`$DDRIBBLE_ZIP`. The default test checks automatic repetition after a
cold start without a host. A digit tests attaching the recorder during
speech, stopping, selecting that phrase, reading its pointer and body
from E7, changing DAC output and returning to idle. The full suite runs
the cold start and all ten selections and the YM test with up to `JOBS` parallel processes
(default 4). MAME's Double Dribble driver substitutes random data for
the busy line, so it cannot validate playback timing.

## PCB

Keep E7 and the other original ROMs fitted. With PCB power off, replace
the 27256 at A6 (690B01) with a 28-pin PicoROM configured as a 27C512.
Check orientation electrically before insertion. Pin 14 is ground and
pins 28 and 1 are tied to the positive supply on the board. The 32 KiB
image appears twice in the 64 KiB file. Pin 1 selects the upper copy,
including the recorder window at F800–FBFF. The reset vector is at FFFE.

Use `jtutil picorom units` to verify the unit name, EPROM type and
recorder capability. Set `UNIT` to that name. Load with the board off.

```sh
image=build/ddrbl-a6-64k.bin
jtutil picorom load "$UNIT=$image" --size 64k
```

After successful readback, keep USB connected and power up the PCB.
Phrase 0 repeats with about half a second of silence between plays.
Recorder firmware accepts digits 0 through 9 to restart a phrase and
repeat it, or uppercase S to hold the VLM in reset. Omit `--send` to
observe only. Selection persists after capture ends until reset or another
command.

```sh
jtutil picorom capture "$UNIT" "$image" --base 0xf800 --duration 6s --send 4 --json > build/events.json
jq -r -f report.jq build/events.json
```

The report shows recorder time in microseconds, selection, state and
the observed busy interval when both edges are present. The CPU polls
for completion approximately every 5 ms. A missing assertion produces
`no BSY`. A stuck assertion produces `BSY timeout` after about 8 s.
Both faults trigger a retry. The recorder observes CPU reads, not analog
voltages.

## Filter measurement

Capture D4 pin 1 and D4 pin 8 simultaneously with matched probes and
a common PCB ground. Save both channels as samples from the same
acquisition. Compare their AC spectra only where the input has enough
energy. This isolates the R14/C19 and R13/C15 network and follower
from the VLM DAC, input coupling and final mixer.

## YM2203 levels

Start with the speaker volume down. Send a single uppercase letter in
place of the phrase digit. A, B and C drive the respective PSG output at
level 15, period 224 (499 Hz), with the 4066 filters open. F keys the last
operator of FM channel 1, G keys all four in phase. Both use algorithm 7,
no feedback, TL 0, block 5, F-number 656 (498 Hz). S mutes both sources.
The tone repeats its marker every 100 ms. Run `./sim.sh ym` to verify
selection, isolation, frequency, level and return to silence.

Measure FM on the buffered YM3014 output D4 pin 14 and PSG on YM2203 C6
pins 20, 19 and 18 for A, B and C respectively. Keep the board load in
place. For the ratio after summing, compare the isolated tones at C4 pin 7.
