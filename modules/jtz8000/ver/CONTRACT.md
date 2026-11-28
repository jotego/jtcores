# jtz8000 interface contract for the test benches

This is the interface between the RTL (`modules/jtz8000/hdl`) and the benches
(`ver/z8002/func`, `ver/z8002/bus`, `ver/z8002/wrap`, `ver/timing`). It comes
from the plan of jotego/jtcores#272 and the changes accepted in the Phase 2
review. The benches rely only on what is written here.

## Core: `jtz8000_core #(UCODE_AW, UCODE_DW)`

All signals are synchronous to `clk`; `cen` is the microcode step enable and
four steps make one Z8000 clock (T-state). The core needs at least one idle clock between
steps (`cen` at most `clk`/2); the latency replay of `jtz8000_cenwrap` needs
`cen` at `clk`/4 or slower.

| port                       | dir | meaning                                                                                                                                                                                        |
|----------------------------|-----|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `rst`, `clk`, `cen`        | in  | reset, clock, step enable                                                                                                                                                                      |
| `bwait`                    | in  | board WAIT, active high (`wait` is a Verilog keyword)                                                                                                                                          |
| `nvi`                      | in  | non-vectored interrupt, active high level                                                                                                                                                      |
| `din[15:0]`                | in  | data in; the even byte address is the high byte                                                                                                                                                |
| `ucode_data[UCODE_DW-1:0]` | in  | microcode control word from `jtz8000_ucode` (index ROM `z8002.uc` plus dictionary), one clock after `ucode_addr`                                                                               |
| `addr[15:0]`, `dout[15:0]` | out | address, data out; byte writes replicate the byte                                                                                                                                              |
| `rd`, `wr`                 | out | read and write, high for the whole transaction                                                                                                                                                 |
| `bw`                       | out | 1 = byte transfer                                                                                                                                                                              |
| `as`, `ds`                 | out | address and data strobes, active high                                                                                                                                                          |
| `st[3:0]`                  | out | Zilog status (refman Table 9-1): 1101 IF1, 1100 other program words, 1000 data, 1001 stack (R15 references), 0110 NVI acknowledge                                                              |
| `ns`                       | out | 1 = system mode                                                                                                                                                                                |
| `bcap`                     | out | the data capture step of a memory transaction                                                                                                                                                  |
| `cdrop`                    | out | high on a clock where `cen` came right after a step and was ignored (`cen & ~ready & ~rst`): a step was lost. The wrappers OR it into their sticky `ovf`; every bench fails if it is ever high |
| `halt`                     | out | an unimplemented instruction word stopped the core (until reset); `sim_halted` in simulation                                                                                                   |
| `ucode_addr[UCODE_AW-1:0]` | out | microcode ROM address                                                                                                                                                                          |

`UCODE_AW` and `UCODE_DW` come from the generated `z8002_cfg.vh`
(`Z8002_UCODE_AW`, `Z8002_UCODE_DW`; `jtframe ucode jtz8000 z8002`). The ROM
holds `Z8002_UCODE_WORDS` words, loaded from `z8002.uc`.

## Bus timing (steps from the step in which AS goes active)

| item                  | steps                                                                                                                                                                                         |
|-----------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| memory transaction    | 12 (T1 T2 T3)                                                                                                                                                                                 |
| AS                    | 0-1                                                                                                                                                                                           |
| read DS               | 4-9                                                                                                                                                                                           |
| write DS              | 6-9                                                                                                                                                                                           |
| WAIT sampled          | step 5; each sample adds one T-state (4 steps), all lanes frozen                                                                                                                              |
| data capture (`bcap`) | step 9 (+4 per wait state)                                                                                                                                                                    |
| NVI acknowledge       | 40 steps (T1 T2 5xTWA T3 T4 T5), DS about 20-29; `rd`, `wr` and `bcap` stay low. Boards decode it with `st==0110 && ds`; the identifier is sampled from `din` at the acknowledge capture step |
| transaction start     | on a T-state boundary from the instruction's ni step                                                                                                                                          |

NVI is sampled at the end of T2 of the last machine cycle; the IF1 that
follows is aborted and fetched again after IRET.

## Simulation observation (`ifdef SIMULATION`, inside `jtz8000_core`)

- `sim_ni`: registered one-clock pulse after the ni step that dispatches an
  instruction. `sim_pc`, `sim_ir`: its address and first word.
- `sim_int`: pulses instead of `sim_ni` when that ni step enters the interrupt.
- `sim_halted`: the error procedure was reached (unimplemented opcode).
- `u_regs.r[0:15]` (r[15] is the system SP), `u_regs.nsp` (normal-mode SP),
  `u_regs.pc`, `u_regs.fcw` (flags in [7:2]: C Z S P/V D H), `u_regs.psap`.

Because `sim_ni` is registered and the core needs an idle clock between steps,
the benches use at least two clocks per `cen` step (`CEN_DIV` >= 2), and four
for the wrappers with a slow memory.

## Measurements

- Instruction cost: `cen` steps between consecutive `sim_ni`/`sim_int` pulses,
  divided by 4, with WAIT low and an ideal memory.
- Reset: `cen` steps with `rst` low up to and including the ni step of the
  first instruction: (9 + 3) x 4 = 48 (the reset cost includes the first IF1).
- The state of an instruction is checked at the next `sim_ni`/`sim_int`, as it
  was right after the ni step.

## Wrappers

- `jtz8000`: core + `jtz8000_ucode` (inferred two-port ROM) + `jtz8000_cenwrap`, with an `ok` input
  (memory ready). `ok` low at the capture step holds `cen`; the lost steps are
  replayed later.
- `jtz8000` and `jtz8000_dual` also give `stl` (sticky: the latency wrapper stalled
  at least once) and `halt`.
- `jtz8000_dual`: two cores sharing one microcode ROM, ports suffixed 0 and 1,
  including the resets `rst0` and `rst1` (no common `rst`).
- Instance names used by the benches: `u_core` (jtz8000), `u_core0`/`u_core1`
  (jtz8000_dual), `u_cenwrap` with `ovf`, and `cen_cpu` inside `jtz8000`.
