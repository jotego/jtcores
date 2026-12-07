# Pole Position sound

Sheets 6B, 7A, 7B, 9A, 9B and 10A: WSG scan of the sound RAM, wave PROM and
gain stages, engine generator, 52XX speech and 54XX noise MCUs with their
analogue paths, and the output mix. `hdl/jtpole_sound.v` connects the parts.
Item numbers refer to `doc/mame-diffs.md`.

## Output mix (`jtpole_sound`)

The four output amplifiers SOUND1-4 (sheet 10A, each clipped at the LM324
swing) are folded to stereo: left = SOUND1 + SOUND3, right = SOUND2 + SOUND4
(sheet 2A: audio board A takes SOUND1+ and SOUND3+, board B SOUND2+ and
SOUND4+). Each SOUND is within -2 V..+1.5 V, so the sum fits 16 bits at
1 V = 8192. The DC of the WSG nodes is removed after the fold.

Pause stops the whole sound board (`snd_cen`) together with the Z80: notes do
not go on, and the 52XX/54XX cannot lose a 06XX transfer.

## WSG (`jtpole_wsg`)

Digital part, sheets 6B, 7A, 7B. Eight voices live in the sound RAM at
83C0-83FF. The scan address is {1111, 1H, 64H, 32H, 16H, 8H, 4H}: voice =
64H-16H, register = 8H-4H, 1H = address bit 5. In each register slot (four
pixels) the bus shows the low page byte (1H=0) and then the high page byte
(1H=1), twice.

Datapath of sheet 7B:

| part        | function                                                                                                                               |
|-------------|----------------------------------------------------------------------------------------------------------------------------------------|
| 10H         | LS273, clocked by 1H: holds the low page byte (frequency or gain)                                                                      |
| 10F/10E     | LS283: high page byte + 10H + carry                                                                                                    |
| 10C         | LS374: the sum, written back to the high page (registers 0-2)                                                                          |
| 10D         | LS174: carry, sum bits 3-0 and 11H's copy of SUM7 of the previous byte. After register 2 it holds the wave index {acc[19:16], acc[15]} |
| 11H         | LS174: SUM7 and the upper nibble of 10H (GAIN2 after register 2)                                                                       |
| 11J/10J/11E | LS273, clocked by SBCLK2: the voice outputs, cleared by CLSON                                                                          |

Strobes of sheet 7A (LS138 7K/L and LS139 7L), all with 2H=1:

| strobe | when                | action                                      |
|--------|---------------------|---------------------------------------------|
| SBCLR  | register 0, 1H=0    | clears 10D (carry)                          |
| SBCLK1 | registers 0-2, 1H=1 | add, write back, clock 10D/11H              |
| SBCLK2 | register 3, 1H=1    | latch gains, channel select and wave sample |

Accumulator: 24 bits at +0x20..+0x22 with the 16-bit frequency at +0,+1 and
byte +2 added to the top byte (the game keeps its low nibble at 0). The wave
index is bits 19-15, as in MAME's 20-bit counter.

The outputs change at every SBCLK2 (once per voice slot, 16 pixels) and hold
the values of the voice whose register 3 was just scanned.

## Engine, digital part (`jtpole_eng`)

Sheet 9B. XSOUND (A200, LS174 12A) and XSON (A300, LS174 11A) are latched by
`jtpole_main`; CLSON low clears them on the board, so they are also masked
here. Two SN7497 in cascade are clocked by 16H (192 kHz):

- 11C: rate XSON[5:0], ENABLE IN, STROBE and CLEAR grounded. Its Z drives the
  UNITY/CASCADE input of 12B and its ENABLE OUT drives ENABLE IN and STROBE
  of 12B.
- 12B: rate B5-B1 = XSOUND[5:1], B0 grounded. Y = ADCLK.

So ADCLK has 64\*XSON + (XSOUND & 62) pulses per 4096 periods of 16H, in the
uneven order of the rate gates. MAME uses ((XSON+1)\*64 + (XSOUND&62) +
1)/4096 at a uniform rate (item 20).

ADCLK clocks LS161 12C + LS393 12D, the ROM address A10-A0; A12-A11 are XSON
bits 4-3. XSON bit 5 is ECS: 12E (136014-111, the second half of MAME's
engine region) is enabled when XSON5 = 0 and 12F (136014-110, the first half)
when XSON5 = 1, so the RTL inverts A13 (item 23).

The ROM output goes straight to the R-2R DAC, without a latch. Here the DAC
byte is taken when `eng_ok` arrives for the current address; the analogue
part samples it 17 pixels after the address change (136 clk). A SIMULATION
check reports bytes that arrive later.

## Sound customs (`jtpole_sndcus`)

Sheet 9A: 52XX 9E (speech samples) and 54XX 9FA (noise). Digital outputs
only: the DACs and filters are in `jtpole_sound` (`jtpole_snd_ana`).

The 52XX reads the speech ROMs 9C/9A/8C/8A through the `pcm` SDRAM bus. MAME
returns 0xFF past the end of the region; A15 high gives 0xFF here, and the
padding of the region covers the rest. SI is high (A12-A15 are address lines)
and TC is grounded. `pcm_cs` stays high: the program reads the data two MCU
machine cycles (7.8 us) after setting the address, so the SDRAM only has to
answer within that time. A SIMULATION check stops if `pcm_ok` is still low one
machine cycle after an address change.

## Analogue model (`jtpole_snd_ana`)

Voltages are relative to VREF (2 V). Constants come from `jtpole_sndcoef.v`
and `jtpole_sndlut.v`, generated by `doc/sndcoef.py` from the component
values.

MAC jobs, once per 16H period (192 kHz), on one pipelined multiplier:

| job   | function                                                                                                                       |
|-------|--------------------------------------------------------------------------------------------------------------------------------|
| 0     | engine gain stage 12M: -Rf/10k x ladder current (XSON[5:3])                                                                    |
| 1-3   | engine band-pass, band-pass and high-pass stages                                                                               |
| 4-6   | CHANL1-3 band-pass stages 9FB on the 54XX DACs (out2, out1, out0)                                                              |
| 7-8   | CHANL4: the fourth order network after the 52XX DAC                                                                            |
| 9     | ENGSND = 4.7k/7.5k/10k mix of jobs 1-3, loaded by the four 15k inputs of sheet 10A; 0 when the 4066 11M is open (XSOUND bit 0) |
| 10-13 | SOUND1-4 = -(47k/10k GAIN n + 47k/15k ENGSND) (12J, sheet 10A)                                                                 |

Filters are direct form I. Every op-amp output, the output amplifiers
included, clips at the LM324 swing (-2 V, +1.5 V). Results are truncated
towards zero, so a filter returns to exactly 0 when its input stops.
Pipeline: operands registered, product registered, accumulator. The job
inputs are sampled at the start of the period, 17 pixels after the engine ROM
address changes.

WSG gain nodes (sheet 7B): in each voice slot the 4051 connects the wave DAC
(loaded LS273 outputs + R82) or CHANLn (470 ohm) to the four nodes GAIN1-4
through the 4066 switched resistors 4.7k/10k/22k/47k. Each node has 0.01 uF
to ground and 10k to the virtual ground of sheet 10A. The shared 4051 output
Vx loads the source:

```
Vx  = (Gs Vs + sum Gi yi) / (Gs + sum Gi)
yi += dt/C (Gi (Vx - yi) - yi/10k)
```

The nodes are stepped every 8 pixels (1.3 us, two steps per voice slot), with
a second pipelined multiplier. The division is bit-serial (24 of the 64
cycles available): the denominator takes about 2500 values, so a reciprocal
table would need 8 M10K blocks and a wide multiplier, while the divider is
exact and needs no DSP or memory block.
