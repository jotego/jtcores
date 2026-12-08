# jtz8000: Zilog Z8002 CPU

A cycle-accurate Zilog Z8002 (non-segmented Z8000) for JTFRAME cores, built on
`jtframe ucode` (see `$JTFRAME/doc/ucode.md`). Issue jotego/jtcores#272.

Status: the microcode implements reset, the non-vectored interrupt entry and
every instruction form of `ver/timing/zilog_cycles.csv` (the 146 forms that
Pole Position runs; polepos2b adds NOP), plus the other addressing modes those op patterns cover
(timings from appendix C). Any other instruction word stops the CPU
(simulation prints the opcode and PC). Not modelled: I/O and block
instructions, VI/NMI/traps, segmentation, internal-operation and refresh bus
cycles.

## Design rules

- Only the microcode sets the timing. One microcode line is one step and four
  steps make one CPU clock (`cycle_factor: 4`). The RTL may only freeze a step:
  the board WAIT freezes the core and the latency wrapper holds `cen`.
- Decoding comes from the YAML: pattern decode and addressing-mode jumps are
  generated into `z8002_dec.vh`. A new instruction needs only microcode, unless
  it needs a datapath operation that does not exist yet (a new field value).
- `jtframe ucode` checks every path in strict mode: each op, mode and
  taken/not-taken path costs what `ver/timing/zilog_cycles.csv` says.

## Files

| file                    | contents                                                                                                          |
|-------------------------|-------------------------------------------------------------------------------------------------------------------|
| `hdl/jtz8000_core.v`    | the CPU: ctrl + regs + bus lane, microcode ROM outside                                                            |
| `hdl/jtz8000_ctrl.v`    | sequencer: step, jsr/ret, ni dispatch, interrupt entry, halt                                                      |
| `hdl/jtz8000_bus.v`     | bus lane: transactions, status, WAIT freeze, data capture                                                         |
| `hdl/jtz8000_regs.v`    | R0-R15 (banked R15), PC, FCW, PSAP, EA, operand muxes                                                             |
| `hdl/jtz8000_alu.v`     | ALU and Z8000 flags                                                                                               |
| `hdl/jtz8000_ucode.v`   | two-port ROM of UCODE_WORDS dictionary indices (`z8002.uc`), each decoded by `z8002_dict()` into the control word |
| `hdl/jtz8000.v`         | one CPU: core + ROM + latency wrapper                                                                             |
| `hdl/jtz8000_dual.v`    | two CPUs sharing one microcode ROM, each with its own reset (`rst0`, `rst1`)                                      |
| `hdl/jtz8000_cenwrap.v` | holds `cen` until memory answers and replays the lost steps                                                       |
| `ucode/z8002.yaml`      | microcode (sparse steps, packed layout)                                                                           |
| `cfg/jtz8000.yaml`      | file list for cores                                                                                               |
| `ver/bringup`           | bring-up bench (`sim.sh`)                                                                                         |
| `ver/timing`            | Zilog cycle table                                                                                                 |

## Using it in a core

In `cfg/files.yaml`:

```yaml
jtz8000:
  - get:
    - jtz8000.yaml
```

The `ucode` entry of `cfg/jtz8000.yaml` makes the JTFRAME tools run
`jtframe ucode jtz8000 z8002` in the build folder. It writes `z8002.uc` (ROM
image, loaded by `jtz8000_ucode`), `z8002.vh`, `z8002_param.vh`,
`z8002_dec.vh`, `z8002_fields.vh`, `z8002_dict.vh` and `z8002_cfg.vh` (included by the RTL;
`z8002_cfg.vh` gives the module parameter defaults). The RTL uses only
generated names: field selects and flags (`<field>_sel`, `<flag>`), value
localparams, `UCODE_AW/DW`, `COND_*` and the bus constants `BUS_<KIND>_*`, so
it never depends on bit positions or on which values the microcode uses. Other benches run the same command in
their own folder before compiling.

### jtz8000 / jtz8000_dual ports

| port                  | meaning                                                                                                                                                                                                                                                |
|-----------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `cen`                 | step enable, 4 per CPU clock, with at least one idle clock between enables (a cen right after a step is ignored). The latency wrapper can only replay lost steps if `cen` runs at clk/4 or slower                                                      |
| `bwait`               | board WAIT, active high. Sampled at T2; each sample adds one T-state                                                                                                                                                                                   |
| `nvi`                 | non-vectored interrupt, active high level. Sampled with NVIE at the end of T2 of the machine cycle before an IF1 (five steps before it starts), it aborts the instruction that IF1 fetches                                                             |
| `ok`                  | memory ready. Low at the data step holds the CPU; tie high for ideal memory                                                                                                                                                                            |
| `din`, `dout`, `addr` | data and address. Bytes: even address on D15-8; byte writes replicate the byte                                                                                                                                                                         |
| `rd`, `wr`            | high for the whole memory transaction (12 steps). Low during the interrupt acknowledge                                                                                                                                                                 |
| `as`, `ds`            | address and data strobes, active high                                                                                                                                                                                                                  |
| `bw`                  | 1 = byte transfer                                                                                                                                                                                                                                      |
| `st`                  | Zilog status ST3-ST0: 1101 IF1, 1100 other program words, 1000 data, 1001 stack, 0110 NVI acknowledge                                                                                                                                                  |
| `ns`                  | 1 = system mode                                                                                                                                                                                                                                        |
| `ovf`                 | CPU time was lost (sticky until reset): the latency wrapper could not store or replay a lost enable (debt full, or a stall while `cen` comes more often than every 4 clocks), or the core ignored an enable (`cdrop`). `ovf0`/`ovf1` in `jtz8000_dual` |
| `stl`                 | the memory was late (`ok` low) at a data step at least once, so the latency wrapper stalled the CPU (sticky until reset). `stl0`/`stl1` in `jtz8000_dual`                                                                                              |
| `halt`                | an unimplemented instruction word stopped the CPU (until reset). `halt0`/`halt1` in `jtz8000_dual`                                                                                                                                                     |

`jtz8000_core` has the same bus ports plus `halt`, `bcap` (the data step, for the
wrapper), `cdrop` (high on a clock where `cen` came right after a step and was
ignored; simulation prints an ERROR), `ucode_data` and `ucode_addr`. Its parameters `UCODE_AW` and
`UCODE_DW` must match the generated `z8002_dec.vh` (the wrappers include it and
pass them; simulation stops if they do not match).

### Bus lane timing (steps from the start token)

```
step   0  1  2  3 | 4  5  6  7 | 8  9 10 11
       T1         | T2         | T3
as     ** **
ds rd               ** ** ** ** ** **
ds wr                     ** ** ** **
rd/wr  0-11; address, status, bw and ns held afterwards
WAIT   sampled at 5: freezes the whole core for 4 steps, then samples again
din    captured into md at 9, usable by the microcode from 10
```

The interrupt acknowledge is 40 steps (T1 T2 5xTWA T3 T4 T5): WAIT sampled at
17 and 25, `ds` from 20 to 29, `st` 0110, `rd`/`wr`/`bcap` low. Boards decode it
as `st==0110 && ds` and drive the identifier on `din`; it is captured at step 29.
The latency wrapper does not stall it, so `ok` is ignored.
All these steps come from the `bus` section of `z8002.yaml`. Internal-operation
transactions (AS pulses with status 0000) and refresh are not modelled.

## FPGA resources

Measured at commit e32f10941 with Quartus Prime 20.1.1 Lite: analysis and
synthesis, fit and timing analysis of `jtz8000` (one CPU: core, microcode ROM
and latency wrapper) and `jtz8000_dual` (two CPUs sharing one microcode ROM).
All ports are virtual pins, `clk` is constrained to 49.152 MHz (20.345 ns) and
`syn/timing.sdc` is added. Slack is the worst setup slack over all timing
models.

| device       | top          |    logic | registers | memory bits | memory blocks | DSP | setup slack (ns) |
|--------------|--------------|---------:|----------:|------------:|--------------:|----:|-----------------:|
| EP4CE22F17C6 | jtz8000      |  4021 LE |       604 |      36,312 |         8 M9K |   0 |           +5.940 |
| EP4CE22F17C6 | jtz8000_dual |  8038 LE |      1208 |      36,312 |         8 M9K |   0 |           +7.129 |
| 5CSEBA6U23I7 | jtz8000      | 1833 ALM |       604 |      36,312 |        8 M10K |   0 |           +7.842 |
| 5CSEBA6U23I7 | jtz8000_dual | 3670 ALM |      1208 |      36,312 |        8 M10K |   0 |           +8.918 |

EP4CE22F17C6 is a Cyclone IV E (SiDi class) and 5CSEBA6U23I7 the Cyclone V of
MiSTer. The memory is the microcode index ROM (`z8002.uc`, 4539 words of 8
bits); the dictionary is logic. `jtz8000_dual` costs two CPUs of logic but only
one ROM: two `jtz8000` instances would need 16 memory blocks instead of 8. The
worst path in every fit is a single-cycle one into the ROM address: from the
bus data register `md` through instruction decoding (Cyclone IV E) or from the
flags in `fcw` through the condition test (Cyclone V).

## Simulation observation

Inside `jtz8000_core`, with `SIMULATION` defined:

- `sim_ni`: one-clock pulse after the ni step that dispatches an instruction;
  `sim_pc` and `sim_ir` hold its address and first word.
- `sim_int`: pulses instead of `sim_ni` when that ni step enters the interrupt.
- `sim_halted`: an unimplemented instruction was reached.
- `u_regs.r[0:15]` (r[15] is the system SP; the normal SP is `u_regs.nsp`),
  `u_regs.pc`, `u_regs.fcw` (flags in [7:2]: C Z S P/V D H), `u_regs.psap`.

Instruction cost = steps between consecutive `sim_ni`/`sim_int` pulses / 4.

## Bring-up bench

```
cd ver/bringup
./sim.sh                 # ideal memory
./sim.sh -w 2            # two WAIT states on one data read
./sim.sh -c 4 -l 40      # step every 4 clocks, memory up to 40 clocks late
```

It needs `jtframe`, `asl`/`p2bin` and iverilog. It checks the register and
memory results, the latency wrapper (it fails if the wrapper overflows),
compares each instruction's cost with the `; @n` comments of `test.asm`, and
runs `dab.py`: DAB after every BCD addition and subtraction (20000 cases)
against the refman table (PDF 94). The
complete functional, timing (every CSV row) and bus benches are in
`ver/z8002` and `ver/timing`.

## Microcode notes

- Pattern ops per mode group: `<OP>_R` (mode 10), `_0` (00: IM/IR) and `_1`
  (01: DA/X). Mode procedures (jumps `src`, `msrc`, `src2`, `dsr`, `dst`, `dtr`,
  `dst2`, `dea`, `ims`, `imw`) return on the step that starts their last
  transaction, so an op's tail is the same in every mode.
- Hidden couplings: `if1`/`ifn` add 2 to PC (and `if1` latches `ipc`); `ack`
  forces system mode until FCW is loaded (`ctl` md or tmp; IRET loads it from
  tmp on the step before the next IF1, so that IF1 has the new N/S); `pred`/`posti`/`push`/`pop` also update
  the pointer register; `sz` and `wd` are latched until the next ni.
- Rep loops: `k16` (MULT, DIV), `sh` (shifts, max(n,1)) and `lm` (LDM count).
- ROM: `layout: packed` and `rom: dict`: `Z8002_UCODE_WORDS` indices of
  `Z8002_UCODE_IW` bits in block RAM plus a `Z8002_UCODE_NDICT`-entry dictionary
  of `Z8002_UCODE_DW`-bit words in logic, shared by two CPUs (one dictionary
  decoder per port). The values are in the generated `z8002_cfg.vh` (in
  November 2026: about 4.5k words, 8-bit indices, 150 entries, 57 bits).
- Microcode pipeline: `ucode_addr` (the next step's address) depends only on
  registered state and holds still between steps; the ROM word arrives one
  clock later and is registered into `u_ctrl.uword` on the step. This keeps
  the ROM and the dictionary out of the one-clock paths, at the cost of one
  idle clock between steps. Reset must last at least 3 clocks so that `uword`
  loads line 0 of the reset procedure.
- Data conditions (`nz`, `mz`, `dz`, `dv`) are registered on the step: a
  condition tests the ALU result of the previous microcode line. `cc`, `cch`
  and `zero` read registers directly.
- `syn/timing.sdc` (listed in `cfg/jtz8000.yaml`) gives the paths between the
  core's step registers two clocks, valid because steps are at least two
  clocks apart. The paths into the ROM address, into `uword`, from/to `ready`
  and the WAIT counter, and everything in the wrappers stay single-cycle.
- Latency wrapper: it delays `cen` by one clock, the same for both CPUs of
  `jtz8000_dual`. Replays need a free clock between enables, so a memory can
  be up to about 44 clocks late on back-to-back transactions at `cen` = clk/4
  before the debt stops shrinking.
- Shared tails (`mtail`, `dtail`) are procedures entered by a jsr that never
  returns, so they use no return level.
