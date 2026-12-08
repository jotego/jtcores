# jtmb88: Fujitsu MB8841/42/43/44 4-bit MCU

`hdl/jtmb88.v` models the Fujitsu MB8840 family NMOS microcontrollers. Namco
used them as the 50XX ... 54XX custom chips (Galaga, Bosconian, Xevious, Dig
Dug, Pole Position) and other games use them as protection or sound MCUs. The
core runs the dumped mask ROMs.

| part   | ROM  | RAM     | pins | P port | serial | IRQ / TC      | parameters                     |
|--------|------|---------|------|--------|--------|---------------|--------------------------------|
| MB8841 | 2 kB | 128 x 4 | 42   | yes    | yes    | own pins      | `ROMW=11`, `RAMW=7`            |
| MB8842 | 2 kB | 128 x 4 | 28   | no     | no     | shared R10/R9 | `ROMW=11`, `RAMW=7`, `PINS=28` |
| MB8843 | 1 kB | 64 x 4  | 42   | yes    | yes    | own pins      | defaults                       |
| MB8844 | 1 kB | 64 x 4  | 28   | no     | no     | shared R10/R9 | `PINS=28`                      |

The instruction set is the same for all of them, except that OUTP has no pins
on the 28-pin parts.

## Ports

| port           | dir | description                                                       |
|----------------|-----|-------------------------------------------------------------------|
| `rst`          | in  | synchronous reset. Restarts at address 0                          |
| `clk`, `cen`   | in  | `cen` is one oscillator clock with `CEN_DIV=6` (see Timing)       |
| `rom_addr`     | out | program address, `ROMW` bits                                      |
| `rom_data`     | in  | program byte. One clock of latency is allowed (`jtframe_prom`)    |
| `k_in[3:0]`    | in  | K port                                                            |
| `o_out[7:0]`   | out | O port latches. OUTO writes A to O3-O0 when CF=0, O7-O4 when CF=1 |
| `p_out[3:0]`   | out | P port latches (OUTP)                                             |
| `r_in[15:0]`   | in  | R pin levels, bit n is Rn. IN, TSTR and TSTD read them            |
| `r_out[15:0]`  | out | R output latches. OUT, SETR, RSTR, SETD, RSTD write them          |
| `o_we`, `p_we` | out | one-clock strobe when the port is written                         |
| `r_we[3:0]`    | out | one-clock strobe per 4-bit R port                                 |
| `irq_n`        | in  | external interrupt, falling edge. TSTI reads the level            |
| `tc_n`         | in  | timer/counter clock, falling edge                                 |
| `sc_n`         | in  | external shift clock of the serial port, falling edge             |
| `si`           | in  | serial data input                                                 |
| `so`           | out | serial data output (SB bit 0)                                     |

The R lines are bidirectional on the chip. To read a line the program writes
a 1 to it first, so the wrapper normally gives `r_in = r_out & external` for
open-drain outputs or `r_in = external` for input-only lines. Outputs are high
after reset, as the data sheet says.

Wrappers for the 28-pin MB8842/44 set `PINS=28`, leave P, SI, SO and SC
unused, use R0-R10 and connect the R9 pin to `tc_n` and the R10 pin to `irq_n`
as well as to `r_in[9]` and `r_in[10]`.

## Parameters

| parameter        | default | description                                                    |
|------------------|---------|----------------------------------------------------------------|
| `ROMW`           | 10      | program address bits: 10 for MB8843/44, 11 for MB8841/42       |
| `RAMW`           | 6       | RAM address bits: 6 for MB8843/44, 7 for MB8841/42             |
| `PINS`           | 42      | 42 or 28 (MB8842/44). Only the simulation assertions use it    |
| `CEN_DIV`        | 6       | `cen` pulses per machine cycle: 6 or 1 (see Timing)            |
| `TIMER_PRESCALE` | 32      | machine cycles per internal timer count. Not in the data sheet |
| `IRQ_CYCLES`     | 3       | machine cycles of the interrupt entry. Not in the data sheet   |
| `PLA`            | 0       | 8-bit output PLA mask option. Not modelled: must be 0          |
| `SO_LATCH`       | 0       | SO output latch mask option. Not modelled: must be 0           |

## Timing

One instruction cycle (machine cycle) lasts six oscillator clocks: the data
sheet gives 3 us for the MB8842/43/44 at 2 MHz without prescaler and states
that the internal shift clock is 1/6 of the clock frequency. Instructions take
one cycle (one byte) or two cycles (two bytes: JPA, EN, DIS, CALL, JPL).

- Connect `cen` at the oscillator frequency with the default `CEN_DIV=6`:
  the clock on the EX pin of the PCB, or half of it if the chip has the
  divide-by-two prescaler mask option. `CEN_DIV` is the number of `cen`
  pulses per machine cycle. With `CEN_DIV=1`, `cen` runs at one sixth of the
  oscillator frequency, one pulse per machine cycle, and `irq_n`, `tc_n` and
  `sc_n` are only sampled once per machine cycle.
- The registers, the RAM and the ports change on the last `cen` of a machine
  cycle: register and RAM writes, port writes, port reads (INK, IN, TSTR,
  TSTD, TSTI), timer prescaler counts and serial shifts in internal clock mode.
- The program address changes on that same `cen` and the byte is read on the
  last `cen` of the next machine cycle. The ROM may have one clock of latency,
  so two machine cycles must not end on consecutive `clk` cycles. With
  `CEN_DIV>1` that always holds; with `CEN_DIV=1`, `cen` must be low for at
  least one `clk` cycle between pulses. A simulation assertion checks it.
- `irq_n`, `tc_n` and `sc_n` are sampled on every `cen`, so a pulse that
  covers one `cen` is seen. The data sheet input timing table (p. 1-32, tcyc =
  oscillator period) asks for IRQ low for at least tcyc+50 ns and TC low for at
  least 2 tcyc+50 ns; the model accepts shorter pulses than the chip.
- Pole Position: the Namco customs get 2H = 1.536 MHz on EX and have no
  prescaler. With `clk` = 49.152 MHz, `cen` is one pulse every 32 clocks with
  `CEN_DIV=6`, or one every 192 clocks with `CEN_DIV=1`. A machine cycle lasts
  3.9 us in both cases.

## Interrupts, timer and serial port

EN and DIS set and clear bits of an 8-bit register: bit 0 serial interrupt,
1 timer interrupt, 2 external interrupt, 3 TO output (not modelled), 4 serial
port with external clock, 5 serial port with internal clock, 6 counter (TC
pin), 7 timer (internal clock).

- An IRQ falling edge sets the external request only if bit 2 was already set.
  Timer overflow (TH:TL from FF to 00) sets VF and the timer request. The
  fourth shift of the serial port sets SF and the serial request.
- At the end of an instruction, if a request is enabled and no interrupt is
  being serviced, the CPU pushes the address of the next instruction with CF,
  ZF and ST, clears all requests, sets ST and jumps to page 0: address 2
  (external), 4 (timer) or 6 (serial), in that priority. The entry takes
  `IRQ_CYCLES` (3) machine cycles. RTI pops the flags too and allows a new
  interrupt at once.
- The timer counts one every `TIMER_PRESCALE` (32) machine cycles in timer mode,
  or on each TC falling edge in counter mode. The prescaler only runs while
  bit 7 is set and keeps its count when stopped.
- In internal clock mode the serial port shifts once per machine cycle, SI into
  bit 3. After four shifts SF is set and the buffer stops shifting until TSTS
  clears SF (TSTS restarts the bit count only if SF was set).
- The stack has four levels and wraps around.

## Data sheet and MAME

Sources: Fujitsu MB8840/MB8840H series data sheet (TM336-A871, January 1987,
39 pages). That edition has no functional description of the timer, the
serial port or the interrupt entry. MAME's `mb88xx.cpp` was the behavioural
reference where the data sheet is silent. Differences and choices:

| topic                            | data sheet             | MAME                                         | jtmb88                             |
|----------------------------------|------------------------|----------------------------------------------|------------------------------------|
| output ports during reset        | high                   | O starts at 0, ports not driven              | high                               |
| SETR, RSTR, SETD, RSTD           | set/reset the line     | read the pins, write back the modified value | modify the output latch            |
| ST after instructions marked "." | "not affected"         | set to 1                                     | set to 1 (note 1)                  |
| ST of SETC/RSTC                  | printed "·Z" (unclear) | set to 1                                     | set to 1 (note 2)                  |
| CF after DAA/DAS                 | "affected"             | bit 4 of the sum (note 3)                    | as MAME (note 3)                   |
| CF of SBC, C, CI, CYI            | "affected"             | 1 on a borrow                                | as MAME                            |
| interrupt vectors                | not given              | 2, 4, 6                                      | 2, 4, 6 (the 54XX program uses 2)  |
| interrupt entry time             | not given              | 3 cycles (marked as unknown)                 | `IRQ_CYCLES=3`                     |
| timer prescaler                  | not given              | 32 cycles (marked as a guess)                | `TIMER_PRESCALE=32`                |
| timer start/stop                 | not given              | counts the cycles of an instruction after it | counts each machine cycle (note 4) |
| timer during interrupt entry     | not given              | counted; 0.264 did not count it              | counted (note 5)                   |
| serial shift rate                | 1/6 of the clock       | clock/6 timer started by EN (a guess)        | once per machine cycle (note 6)    |
| serial external clock            | supported              | fatal error                                  | supported                          |
| serial buffer after SF           | not given              | frozen until TSTS                            | frozen until TSTS                  |

1. 52XX 026-033: `CI; JMP 033` falls through only with ST=0, then LI, OUTO,
   SETC, OUT... and `JPL 058` must jump.
2. 50XX 41B `RSTC; JMP 41E` and 58D `SETC; JMP 590` must jump.
3. MAME takes CF from bit 4 of the sum, so CF is cleared when there is no
   adjustment or when CF=1 and A+6 < 16. 50XX 58A-590 (`ADC; JMP 58F; DAA;
   SETC`) sets the decimal carry by hand after DAA when ADC carried.
4. With the enable bit of the previous cycle: the two cycles of the EN that
   starts the timer are not counted, those of the DIS that stops it are.
5. With MAME 0.264 the 52XX timer interrupt comes every 67 machine cycles
   instead of 64.
6. At the end of the machine cycle, from the cycle after EN. This phase is
   jtmb88's own choice: SF is set one instruction later than in MAME (2
   instructions differ in a 4.3 M-instruction 51XX trace, SB in the first 4
   instructions of the 52XX trace).

## Limitations

These features are not modelled. When `SIMULATION` is defined, `jtmb88.v`
checks for each of them and stops the simulation with an `ERROR` message, so a
future use that needs one is caught:

| feature                                  | assertion fires when                                                                        |
|------------------------------------------|---------------------------------------------------------------------------------------------|
| 8-bit output PLA mask option             | `PLA` is not 0. OUTO always works as two 4-bit ports                                        |
| SO output latch mask option              | `SO_LATCH` is not 0. SO is always SB bit 0                                                  |
| TO synchronous timing output             | EN sets bit 3                                                                               |
| both serial shift clocks at once         | EN bits 4 and 5 are set together (MAME stops here too)                                      |
| timer and counter at once                | EN bits 6 and 7 are set together                                                            |
| serial port on the 28-pin parts          | `PINS=28` and EN sets bit 4 or 5                                                            |
| R9/TC and R10/IRQ selection on MB8842/44 | `PINS=28`, the counter (external interrupt) is enabled and the R9 (R10) output latch is low |
| `cen` faster than the ROM read allows    | two machine cycles end on consecutive `clk` cycles                                          |

The SC pin as shift clock output in internal clock mode is not modelled
either, but the Namco 51XX and 52XX programs enable that mode without using
the pin. So enabling it prints a `WARNING` once instead of stopping. The
mask options cannot be seen from the program, so their checks rely on the
wrapper declaring them through the parameters.

Other differences, which no assertion can detect:

- Ports change and inputs are sampled on the last `cen` of the machine cycle.
  Figs. 16 and 17 of the data sheet place output changes and input sampling at
  other phases of the cycle, relative to the SC/TO synchronous output.
- The timer prescaler and the interrupt entry time come from MAME, and the
  serial phase is jtmb88's own choice; none is in the data sheet. They need a
  real chip to settle (see `pcb-chip-characterization`). The 52XX uses the
  internal timer for its sample rate, so `TIMER_PRESCALE` affects its pitch.
- MAME 0.264 runs the 52XX timer interrupt 3 cycles slower than jtmb88 and
  current MAME. Compare 52XX output value sequences against 0.264, not their
  timing, or build `polepos` from `~/mame/main`.
- The internal RAM is not reset, like on the chip. Simulations that compare
  with MAME clear it first.

## Verification

- `ver/ops` (simunit): 126 hand-written cases covering every instruction,
  flags, cycle counts, port values and write strobes, SO, interrupts
  (priority, clearing, no nesting), timer, serial port with both clocks and
  one-clock IRQ/TC pulses. Expected values come from the data sheet; the cases
  that rely on MAME are marked in `init.go`. It runs three times: default,
  `CEN_DIV=1` and `ROMW=11`/`RAMW=7`.
- `ver/trace` (not a simunit): replays a MAME trace and compares the state
  before every instruction, including the cycle count, the timer and the
  serial buffer. Its inputs come from MAME and the Namco ROMs, so they are not
  in the repository: `mktrace.sh` rebuilds them on a machine with MAME and the
  ROM sets. Port writes are not compared yet (planned with the custom
  wrappers). Results are in `ver/trace/README.md`: all four Namco programs and
  the exercisers match MAME 0.264, apart from the serial phase and the 0.264
  timer difference above.
- `verilator --lint-only -Wall` is clean for the parameter sets above, with
  and without `SIMULATION`.

## Resources

Stand-alone fits with default parameters, Quartus 20.1, 49.152 MHz clock:

| device                          | logic     | registers | block RAM | setup slack |
|---------------------------------|-----------|-----------|-----------|-------------|
| Cyclone V 5CSEBA6U23I7 (MiSTer) | 474 ALMs  | 421       | 0         | 7.7 ns      |
| Cyclone IV E EP4CE22F17C6       | 1,112 LEs | 421       | 0         | 5.5 ns      |

The 64-nibble RAM and the stack are in registers. The program ROM is outside
the module: 1 kB of BRAM per MB8843/44.
