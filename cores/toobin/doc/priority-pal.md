<!--
SPDX-FileCopyrightText: 2026 Andrea Bogazzi
SPDX-License-Identifier: GPL-3.0-or-later
Date: 02-12-2026
-->

# Toobin' 7E priority PAL

Atari part 136061-1151 is marked PAL16L8A in the Toobin' parts list and on SP-320 sheet 15, PDF pages 92–93. Caius's replacement fuse map identifies CUPL device `g16v8s`, revision 01, dated 7 October 2019.

The supplied archive is `Toobin_136061-1151.zip` with SHA-256 `a61c24c9b88fa713f65c67f696d63f344d8a3ad23ab78d1ac81c3ebf910b2e4a`. Its sole member `Toobin_136061-1151.jed` is 902 bytes with CRC32 `87410b24` and SHA-1 `a21ffbabea747748be3b7b11b5b3ee794852f14d`.

```sh
jedutil -view Toobin_136061-1151.jed GAL16V8
```

`jedutil` reports combinational active-low outputs on 13, 14, 15, and 16. Pins 13 and 14 provide feedback resources, and neither active equation uses that feedback. `/oN` is the active-low equation for physical output pin N. `/iN` is the complement of input pin N. All four outputs have their enables held high.

```text
/o13 = i1 & /i2 & /i5 & /i6 & i8 & i11 +
       i1 & /i3 & /i4 & i5 & /i6 & i8 & i11 +
       i1 & /i2 & /i5 & /i6 & /i8 & i9 +
       i1 & /i3 & /i4 & i5 & /i6 & /i8 & i9 +
       i1 & i4 +
       i1 & i6 +
       i1 & i7
o13.oe = vcc

/o14 = i1 & /i6 & /i7
o14.oe = vcc

/o15 =
o15.oe = vcc

/o16 =
o16.oe = vcc
```

| Pin | Atari net | FPGA port or destination |
| --- | --- | --- |
| 1 | /CRAM | `cram_n`, active low for CPU color RAM access |
| 2, 3 | LBPRI0, LBPRI1 | `mo_priority[0]`, `mo_priority[1]` |
| 4 | 11E output | `mo_transparent`, high when all four object pixel bits are zero |
| 5 | LBPIX3 | `mo_pixel3` |
| 6, 7 | ANPIX0, ANPIX1 | `alpha_pixel[0]`, `alpha_pixel[1]` |
| 8 | PFPIX3D | `pf_pixel3` |
| 9, 11 | PFPRI0D, PFPRI1D | `pf_priority[0]`, `pf_priority[1]` |
| 13 | Mux SA | `source_sel[0]`, physical output level to the 74F153s' pin 14 |
| 14 | Mux SB | `source_sel[1]`, physical output level to the 74F153s' pin 2 |
| 15, 16 | Open | No FPGA consumer |
| 10, 20 | GND, +5 V | Supply |

The mux selects playfield, motion object, alpha, and CPU for SB:SA values `00`, `01`, `10`, and `11` respectively. In `jttoobin_priority`, PFPIX3D selects the playfield priority bit and LBPIX3 selects the object priority bit. The active-low pin 13 equation folds into `cram_n & (alpha_opaque | mo_transparent | (pf_high & !mo_high))` because `alpha_opaque` and `mo_transparent` already cover the omitted terms. The active-low pin 14 equation is `cram_n & !alpha_opaque`. The FPGA color RAM has separate CPU and scanout ports. During scanout `jttoobin_video` uses the priority PAL with `cram_n` high and a transparent motion-object input until that layer is implemented.

Verilator compared the two physical output levels against the expanded `jedutil` terms for all 1,024 assignments to the ten input pins. All combinations matched.
