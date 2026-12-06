<!--
SPDX-FileCopyrightText: 2026 Andrea Bogazzi
SPDX-License-Identifier: GPL-3.0-or-later
Date: 02-12-2026
-->

# Toobin' JSA 2L address PAL

Atari part 136056-2101, marked PAL16L8A at 2L on the stand-alone audio PCB, is listed for Toobin’s A043713-24 audio PCB on PDF page 52 and drawn on SP-320 sheet 20 (PDF pages 102–103). The parts list has no 2M READY PAL. The 1J READY input follows its pull-up. Andrea supplied the decoded pin equations as text. The original fuse map, board revision of the dump, and its decode command are unknown. All supplied outputs are combinational. The equation text gives no separate output-enable terms.

Here `!oN` is the asserted level of an active-low output. `oN` is the physical level of an active-high output. `#` means OR.

```text
!o12 = i1 & i9
     # i1 & i11
     # i1 & i7 & i8
!o13 = !i6 & !i7 & i8 & !i9 & !i11
!o14 = i2 & i6 & !i7 & i8 & !i9 & !i11
!o15 = !i8 & !i9 & !i11
 o16 = i4 & i8
     # !i7 & i8
     # i8 & i9
     # i8 & i11
 o17 = i3 & i7
     # i7 & !i8
     # i7 & i9
     # i7 & i11
!o18 = !i1 & i2 & !i8 & !i9 & !i11
     # !i1 & i2 & !i6 & !i7 & !i9 & !i11
!o19 = i1 & i2 & i5
     # i1 & i2 & !i6
     # i1 & i2 & i7
     # i1 & i2 & !i8
     # i1 & i2 & i9
     # i1 & i2 & i11
     # !i2 & i6 & !i7 & i8 & !i9 & !i11
     # !i1 & !i5 & i6 & !i7 & i8 & !i9 & !i11
```

| Pin | Audio PCB net | Connection and FPGA signal |
| --- | --- | --- |
| 1 | SR/W | 1J 6502 read/write, `rnw` |
| 2 | Φ2 | 1J 6502 bus phase, `phi2` |
| 3, 4 | BA12, BA13 | 3H I/O latch from SD6 and SD7, `bank[0]` and `bank[1]` |
| 5 | SA9 | 1J sound CPU address bit 9, `addr[9]` |
| 6–9, 11 | SA11–SA15 | 1J sound CPU address bits 11–15, `addr[15:11]` |
| 12 | /ROM | 2K ROM CE, `rom_n` |
| 13 | /YAM | 2F YM2151 CS, `yam_n` |
| 14 | /REST | 4M LS138 low enable and 3K POKEY low select, `rest_n` |
| 15 | /RAM | 2H RAM CS1, `ram_n` |
| 16, 17 | A13B, A12B | 2K ROM address bits 13 and 12, `rom_bank[1:0]` |
| 18 | /SWR | 2H RAM WE and 2F YM2151 WR, `swr_n` |
| 19 | /SRD | 2H RAM and 2K ROM OE, 2F YM2151 RD, and 4M LS138 high enable, `srd_n` |
| 10, 20 | GND, VCC | Supply |

`jttoobin_jsa_decode` factors the shared address terms. It selects 8 KiB of RAM, mirrors the YM2151 through 0x2000–0x27FF, and supplies a four-page ROM window at 0x3000–0x3FFF. The remainder of the ROM starts at 0x4000. For the 0x2800–0x2FFF region, /REST gates peripherals during Φ2 and /SRD also controls the LS138's read and write windows through SA9. The 4M LS138 selector pins C, B, and A take SA9, SA2, and SA1. POKEY uses /REST and SA10 separately from the LS138.

Verilator compared all eight physical output levels against the supplied equations for all 1,024 input combinations. All combinations matched.
