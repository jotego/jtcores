# jtmb88 trace comparison

`test.v` replays a MAME trace of a Namco 5xXX MCU of `polepos` against
`jtmb88`. Before each instruction it compares the address, A, X, Y, the stack
pointer, the EN/DIS register, ST, ZF, CF, VF, SF, TH:TL, SB and the number of
machine cycles since the first record. Mismatches are counted per class
(core, cycles, VF, SF, timer, SB). Port writes are not compared yet; that is
planned with the custom wrappers (`jtcus5x`).

This is not a simunit test. Its inputs are a MAME trace and, for the Namco
programs, the ROM itself, so they are not kept in the repository. The scripts
rebuild them on a machine with MAME and the ROM sets:

| file           | purpose                                                           |
|----------------|-------------------------------------------------------------------|
| `mktrace.sh`   | runs MAME headless with `trace5x.lua` and converts the trace      |
| `trace5x.lua`  | child script of `$JTFRAME/mame/mamedbg.lua` that writes the trace |
| `trace2hex.py` | turns the trace into the records that `test.v` reads              |
| `exerciser.py` | writes a random test program for the 54XX socket                  |
| `run.sh`       | builds `test.v` with Verilator and compares one record file       |
| `test.v`       | the bench                                                         |

## Stimulus

`trace2hex.py` rebuilds the inputs from what the program read, instruction by
instruction: INK and IN give the value read, TSTR and TSTD give one line from
the ST result, and each input keeps its last known value between reads. A test
right before an interrupt entry loses its result (ST is overwritten), so that
line keeps its old value. The IRQ pin is the IF flag of each line. A TC pulse
is inserted where TH:TL changed in counter mode. SI is a constant (`run.sh`
argument). Inputs are applied when the previous instruction ends.

## Results (MAME 0.264, 1500 frames, coin at frame 1000)

| program                   | SI  | instructions | interrupts 2/4/6 | TC pulses |      core |    cycles |  VF |  SF |     timer |  SB |
|---------------------------|-----|-------------:|------------------|----------:|----------:|----------:|----:|----:|----------:|----:|
| 51XX                      | 0   |    4,264,961 | 10030/0/0        |      1256 |         0 |         0 |   0 |   2 |         0 |   0 |
| 52XX                      | 1   |    5,065,988 | 0/83065/0        |         0 | 2,224,816 | 5,065,205 |   2 |   2 | 2,935,166 |  18 |
| 52XX, 0.264 timer variant | 1   |    5,065,988 | 0/79203/0        |         0 |         0 |         0 |   0 |   2 |         0 |   4 |
| 53XX                      | 0   |    4,999,121 | 20040/0/0        |         0 |         0 |         0 |   0 |   0 |         0 |   0 |
| 54XX                      | 0   |    5,124,451 | 5012/0/0         |         0 |         0 |         0 |   0 |   0 |         0 |   0 |
| exerciser seed 1          | 0   |    4,725,173 | 17537/0/0        |         0 |         0 |         0 |   0 |   0 |         0 |   0 |

- 51XX SF and 52XX SF/SB: the serial port phase after EN, which is jtmb88's own
  choice (see the module README). They happen right after the serial port is
  enabled.
- 52XX: MAME 0.264 does not count the timer during the 3 interrupt-entry
  cycles, so its timer interrupt period is 67 machine cycles against 64 in
  jtmb88 and current MAME. The variant, which only changes the prescaler to
  0.264's behaviour (no count during the entry, the two EN cycles counted),
  matches. Logs and the variant are in `/nobackup/tasks/jtmb88/artifacts/traces-20261128/`.
- The table comes from inputs rebuilt with `mktrace.sh` on 2026-11-28. The
  number of instructions changes slightly from one MAME run to another.
- Earlier runs with the previous record format: 54XX 11.2 M instructions and
  exerciser seeds 2 and 3, 4.7 M each, no mismatches. Together the runs cover
  all 70 instructions.

## Reproduction

Requires MAME 0.264 or later, Verilator and the `polepos`, `namco51`,
`namco52`, `namco53` and `namco54` ROM sets (default folder `~/.mame/roms`,
set `ROMS` to change it). Source `setprj.sh` first. Everything is headless:

```bash
W=/tmp/jtcores-$(id -u)/jtmb88/exec      # scratch
./mktrace.sh 51 $W/51                     # MAME run, writes rom.bin and records.txt
./run.sh $W/51/rom.bin $W/51/records.txt $W/51/run 0   # last argument: SI level
```

`mktrace.sh` prints the matching `run.sh` command. Programs: `51`, `52`, `53`,
`54`, or `ex<seed>` for an exerciser (`ex1` was the old simunit program).
`MAME` selects the MAME binary (default `mame`), `NF` the number of frames
(1500) and `COIN` the frame of the coin insertion (1000). Each trace log takes
about 300 MB and is deleted after the conversion unless `KEEP=1`; each record
file takes about 200 MB. A MAME run takes a few minutes and so does each
comparison.

`trace5x.lua` starts the trace at an early instruction (`BP`): 51XX 7e, 52XX
17, 53XX 7, 54XX 6, exerciser 40. For an exerciser, `mktrace.sh` puts the
program in a scratch ROM folder as `namco54/54xx.bin` ahead of the ROM path;
MAME warns about the checksum and runs it. The exerciser reads K and R0 only
at the start of its interrupt handler and never starts the internal timer or
the serial port.

`run.sh` checks no record count by default. Define `EXP_REC` (and
`EXP_V2/V4/V6`) in `test.v` to check the number of records and interrupt
entries.
