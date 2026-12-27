# jtnamco: Namco 06XX and the 51XX/52XX/53XX/54XX customs

Shared Namco custom chips of the early 1980s boards (Galaga, Bosconian,
Xevious, Dig Dug, Pole Position). The 5xXX chips are Fujitsu MB8843/MB8844
MCUs: the wrappers run the dumped mask ROMs on `modules/jtmb88`. The 06XX is
plain logic.

A core lists them in `cfg/files.yaml` (this also brings in `jtmb88`):

```yaml
jtnamco:
  - get:
    - jtnamco.yaml
```

The MCU programs come from MAME's device ROM sets (`namco51.zip` ...
`namco54.zip`) through `zip.alt` in `mame2mra.toml` and are BRAM PROMs in
`mem.yaml` (see `cores/pole/cfg`). Each wrapper has a 10-bit `rom_addr` and
takes `rom_data` one clock later (`jtframe_prom`).

| module  | chip | part   | role                                         |
|---------|------|--------|----------------------------------------------|
| jtcus06 | 06XX | logic  | CPU interface to four customs, NMI generator |
| jtcus51 | 51XX | MB8843 | coins, credits, start, inputs                |
| jtcus52 | 52XX | MB8843 | sample player (speech)                       |
| jtcus53 | 53XX | MB8843 | input multiplexer (steering, DIP switches)   |
| jtcus54 | 54XX | MB8844 | noise generator, three 4-bit outputs         |

Usage by game (MAME `namco06.cpp`): Galaga 51/54, Bosconian 51/50/54 and
50/52, Xevious 51/50/54, Dig Dug 51/53, Pole Position 51/53/52/54. The 50XX
is not here yet.

## Clocks

All modules run on `clk` with clock enables. The MCU `cen` is one
oscillator clock (the EX pin); the MCU divides it by 6 for its machine cycle
(1.536 MHz on Pole Position, so `cen` once every 32 clocks at 49.152 MHz).
`cen` pulses must be at least two clocks apart (see the jtmb88 README).
The 06XX `cen` is the active edge of its CLOCK pin (64H, 48 kHz on Pole
Position and Galaga).

## jtcus06

| port                 | dir     | description                                                           |
|----------------------|---------|-----------------------------------------------------------------------|
| `sel`                | in      | 1: control register, 0: data (an address line, A8 on Pole Position)   |
| `we`                 | in      | one-clock strobe per CPU write                                        |
| `din`, `dout`        | in, out | CPU data. `dout` is combinational: control register, or the read data |
| `nmi_n`              | out     | CPU NMI                                                               |
| `io_n[3:0]`          | out     | /IO lines = MCU /IRQ. `io_n[n]` follows control bit n                 |
| `rw`                 | out     | R/W pin, to K3 of the 51XX                                            |
| `wr_data`, `wr[3:0]` | out     | data and one-clock write strobes for the selected chips               |
| `rd0`-`rd3`          | in      | data of each chip, 8'hff for chips that do not drive the bus          |

Chip select order: `io_n[n]` is control bit n and `rdn` its data. The
games use bit 0 for the 51XX (or 50XX on the Bosconian video board), so
boards wire it to the 51XX. On Pole Position (sheets 8B, 9A) bit 0 leaves
on pin 13 (51XX), bit 1 on pin 12 /IO3 (53XX), bit 2 on pin 11 /IO2 (52XX)
and bit 3 on pin 10 /IO1 (54XX). MAME's pinout header names pins 10-13
/IO1-/IO4, the opposite order to the control bits.

Control register: bits 3-0 chip selects, bit 4 read (1) or write (0), bits
7-5 divider n. With n>0 the clock is divided by 2^n into a square wave: the
selected `io_n` lines and `nmi_n` are low during its high half. In read mode
the first NMI pulse is suppressed so that the chip can prepare its byte.
n=0 stops the wave and releases `nmi_n` and `io_n` at once. `rw` takes bit 4
at the start of each high half. A data write in write mode reaches every
selected chip; a read in read mode returns the AND of the selected chips; a
read in write mode returns 0.

The timing follows MAME's `namco06.cpp`: the first edge is the first active
clock edge after the control write, then one edge every 2^(n-1) clock
periods. On Pole Position this gives the MAME NMI times exactly (see the
bench in `cores/pole/ver/cus`).

## jtcus51

`rst` (active high; drive it from a register: IOSEL low on Pole Position), `cen`, `rom_addr`/`rom_data`, `irq_n` (06XX
`io_n`), `rw` (06XX), `wr`/`din` (06XX write), `dout` (to the 06XX `rd`
input), `rin[15:0]` (R0-R15 pins), `tc_n` (/TC pin: /VBLANK on Pole
Position, so the timer counts when the blanking starts), `pout[3:0]` (P
port: coin counters, active low on Pole Position).

The O port pins are the 06XX data bus, and K0-K2 read its low bits back. As
in MAME, the bus is a latch written by the MCU (OUTO) or by the 06XX; K3 is
the 06XX R/W pin. SI is low.

## jtcus52

Command (K0-K3) latched from the 06XX data bus. `pcm_addr[15:0]` is
`{O7-O0, R15-R8}` and `pcm_data` goes to R0-R7: the ROM must answer within
one machine cycle (3.9 us at 1.536 MHz), since the program reads the data at
least one instruction after setting the address. `si`: 1 when A12-A15 are
address lines (Pole Position), 0 when they are chip enables (Bosconian).
`tc_n`: external sample clock (grounded on Pole Position, a 555 on
Bosconian). `snd[3:0]` is the P port (DAC) with a write strobe.

## jtcus53

`kin[3:0]` (K1-K3 select the mode; 0 on Pole Position), `rin[15:0]` (four
input ports), `dout` (O port to the 06XX), `pout` (P port: external
multiplexer selects). TC, SI and SC are unused.

## jtcus54

Command byte latched from the 06XX data bus: bits 7-4 on K, bits 3-0 on
R0-R3. Outputs `out0` (O0-O3), `out1` (O4-O7), `out2` (R4-R7) with write
strobes `o_we` (OUTO) and `r_we` (writes to R4-R7).

## Differences with MAME

- Output latches start high after reset (data sheet), MAME starts them at 0.
  No difference was seen on Pole Position: the programs write their ports
  before the CPU reads them.
- SETR/RSTR modify the output latch (jtmb88). MAME reads the pins and writes
  back, which clears the other bits of ports with no input callback. On
  Pole Position the 54XX uses them on R8/R9 only (unconnected pins).
- The 51XX bus latch keeps its value across an MCU reset; it is reset to
  0xFF here.

## Resources

Stand-alone fits, Quartus 20.1, 49.152 MHz clock (20.35 ns), all ports on
virtual pins. The MCU wrappers are jtmb88 plus a few registers; the program
ROM (1 kB of BRAM) is outside. Slack is the worst setup slack over the
timing corners.

| module  | Cyclone V 5CSEBA6U23I7 | Cyclone IV E EP4CE22F17C6 | registers | block RAM |
|---------|------------------------|---------------------------|----------:|----------:|
| jtcus06 | 72 ALMs, +17.2 ns      | 74 LEs, +16.9 ns          |        18 |         0 |
| jtcus51 | 480 ALMs, +5.5 ns      | 1,021 LEs, +5.0 ns        |       406 |         0 |
| jtcus52 | 491 ALMs, +5.2 ns      | 1,053 LEs, +4.9 ns        |       410 |         0 |
| jtcus53 | 470 ALMs, +6.6 ns      | 1,009 LEs, +4.8 ns        |       395 |         0 |
| jtcus54 | 476 ALMs, +4.8 ns      | 1,033 LEs, +4.9 ns        |       405 |         0 |

## Verification

`ver/cus06` (simunit, no ROMs, runs on GitHub) checks the 06XX: dividers 1-7,
read stretch, stop, R/W, the AND of the selected chips and the write
strobes.

`cores/pole/ver/cus` replays a MAME run of Pole Position (boot, coin, gas,
steering, other inputs) into the 06XX and the four customs and compares
every byte the Z80 reads, the NMI times, READY and the ADC, the coin
counters and the 52XX/54XX outputs. Results are in its README.
