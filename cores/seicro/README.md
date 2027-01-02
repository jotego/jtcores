# Seicro CPU compatibility

Seicross, Sector Zone, Frisky Tom and Radical Radial share the Z80 program
ROM with an MCU. Most sets use the NSC8105. `sectrzont` and `friskytb` use
the MC6802 opcode order. The MCU runs at 3.072 MHz with four phases per E
cycle (768 kHz). Both interrupt inputs are tied low.

The [MC6802 profile](../../modules/jt680x/ucode/6802.yaml) covers 197
documented opcodes. The [NSC8105 profile](../../modules/jt680x/ucode/nsc8105.yaml)
adds BRN, direct JSR and four NSC operations. The shared `jtnsc8105` module permutes
opcode bits 6/7 and 0/1 only in NSC mode. Operand bytes are unchanged.

## Extended ADDX

For NSC8105 raw `$FC`, the core reads a 16-bit address, adds the addressed
word to X and updates NZVC. MAME's `cycles_nsc8105` lists four E cycles.
We use five because the 8-bit bus transfers one byte per E cycle and the
instruction needs two address bytes and two data bytes before the next
opcode fetch. The test measures all five transfers from fetch to fetch.
Silicon timing remains unverified.

## Frisky Tom set 3

MAME credits `friskytb` to Nichibutsu and assumes an HD46802P or compatible
MCU. The ROM contains `FC FF 62` at `$D9E1`. With coin at frame 720
and start at 752, a 35-second MAME 0.282 MCU trace hit this PC twice.
Both times the next instruction was `LDA $00,X` at `$D9E4`. MAME's
`m6800_insn` dispatches `$FC` to `illegl3`, which advances the PC by two
more bytes without changing registers or flags. The corresponding NSC
routine in `friskyt` uses ADDX at `$D9E5`. The similar code suggests a
leftover NSC instruction, but does not establish what the physical CPU does.

The [ROM patch](cfg/mame2mra.toml) replaces these three bytes with
`01 01 01` only for `friskytb`. The shared program ROM starts at MCU
address `$8000`, so the patch offset is `$59E1` before the MRA header.
The three MC6802 NOPs reach `$D9E4` with registers and flags unchanged.
They take six E cycles, compared with four for MAME's illegal instruction.
The real chip's behaviour at `$D9E1` remains unknown.

## Undocumented immediate stores

MAME implements stores to the operand bytes at `$87`, `$8F`, `$C7` and `$CF`
(raw `$47`, `$4F`, `$C7` and `$CF` on NSC8105). None appeared at executed
MCU instruction addresses in 35-second MAME 0.282 traces of the ten supported
sets, including coin and start inputs. The check matched each traced PC to
the shared ROM at offset `PC - $8000`. The two Radical Radial runs used a
blank placeholder for the missing, unused PLD region. All program ROM CRCs
matched the database. Other execution paths remain untested.

The reference tables are in MAME's `src/devices/cpu/m6800/m6800.cpp` and
the handlers in `6800ops.hxx`. See [hardware verification](doc/hardware_verification.md)
for bus arbitration and [pending checks](doc/pending_verifications.md)
for remaining schematic uncertainties.

## Known limitations

Audio levels and filtering are provisional. The remaining board checks cover
address decoding, control signals, video timing and buffering, colour PROMs,
PAL and clock timing, reset and watchdog wiring, and the analogue audio path.
