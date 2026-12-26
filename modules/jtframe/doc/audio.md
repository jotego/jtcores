# Audio Processing (Filters!)

There are facilities to help with the upsampling needed for DACs. Some modules need a hex file containing coefficient values to be copied into the MiST(er) folder for compilation. The hex files are available in the `hdl/sound` folder.

## jtframe_fir

The module **jtframe_fir** applies a FIR filter of up to 127 coefficients to a stereo signal: `out[n] = sum c[k]*in[n-k]`. The coefficients are Q15 (0x7FFF is 1.0), so a filter whose coefficients add up to 1 has 0 dB gain at DC, and the output saturates to 16 bits. Shorter filters are zero padded. It processes one coefficient per clock and needs KMAX+4 clock cycles per sample: 131 for the default KMAX of 127, which fits a 192 kHz sample from a 48 MHz clock. It takes two memory blocks: the coefficients and the sample history.

`jtframe mem` converts the `fir` CSV file of an audio channel to the hex file, scaling each coefficient by 0x7FFF. It refuses files with more than 127 coefficients or with coefficients outside [-1,1).

### Sallen-Key low-pass stages

Specify the circuit parts in a channel to generate `fir_<channel>.csv` and its
`fir_<channel>.hex` synthesis image automatically:

```yaml
audio:
  channels:
    - { name: pcm, module: jt7759, rsum: 5.1k, sallen-key: { R1: 5.6k, R2: 10k, R3: 5.6k, C1: 22n, C2: 4.7n } }
```

`R3` is optional. When present, the effective first resistance is `R1||R3`,
and the channel's `pre` gain becomes `R3/(R1+R3)`. Do not set `pre` separately
with `R3`. The natural frequency is
`1/(2*pi*sqrt((R1||R3)*R2*C1*C2))`, using `R1` when `R3` is absent. Values
outside 1–24 kHz produce a warning. The generated 68-tap FIR is the sampled
second-order circuit response at the 192 kHz audio rate.

## jtframe_dcrm

IIR filter to remove the DC value of a signal.

## jtframe_jt49_filters

This covers the usual situation of having two JT49 instances in a core. This module will add the two outputs, remove DC and filter out frequencies about 14kHz (for a JT49 clock of 1.5MHz). There is a qip file for this module.

# Audio Parameters in mem.yaml

Schematic information can be translated to parameters in `mem.yaml` to automatically compute low-pass and high-pass filters and gain balance.

![Filter example](images/rsum1.png)

```
rsum: 1k+1k+1.2k = 3.2k
rc: [ r: 1k, c: 33n ]
```

If the filter is of second order without an amplifier separating each filter pole, an equivalent 2-stage single-pole filter must be calculated. See the image below.

![second-order filter in a single stage](images/rc-equivalent.png)

## Accumulator width and gain

Set `sum_bits` in [audio_mod.yaml](../hdl/sound/audio_mod.yaml) to the number
of extra high bits retained in the output when a module combines voices.
The default is zero. The value must be smaller than `data_width`. Leave it at
zero when the output is scaled or clipped back to the original range.
Low bits padded for alignment do not count.

The mixer aligns samples by their most significant bit. Each extra high bit
therefore halves the contribution of one voice. Before normalizing all gains,
`jtframe mem` multiplies the resistor network gain by
`pre * vpp * 2^sum_bits`. Keep `vpp` relative to the 5 V supply for one voice,
including any attenuation from analog multiplexing. Explicit `audio.pcb`
tables have their own gain calculation.

Use `jt03_psg` for the combined 10-bit YM2203 output. Three 8-bit voices
need two extra bits, giving a factor of four. The maximum-of-three mode
keeps the same 10-bit alignment. Use `jt03_psg_split` for each separate
8-bit output, for instance when voices have independently switched filters.
Both use the same estimated unloaded level of 1.42 Vpp and output resistance
of 189 ohms. Include the load in the board's resistor model.

The 10-bit `vlm5030` uses an effective `vpp` of 0.323. This is the median
of three speech measurements at the DAC pin on Double Dribble, before
the board preamp. See the [calibration procedure](../../../cores/ddrbl/ver/audiorc/README.md).
Use the board's own `pre` and filter network when adding a new design.
The existing Yie Ar Kung-Fu and Super Basketball family mixes were tuned
with `vpp` at 0.5. Their original `pre` values of 1 and 2.74 have been
scaled by 0.5/0.323 to preserve those mixes pending measurements.

For `jt6295`, the four-way multiplexed DAC gives each voice one quarter of
the output time. Its `vpp` of 0.25 and two extra bits give a combined factor
of one. The values for `jt89`, `jt12` and `jtcus30` preserve their previous
effective gains of 0.66, 2.6 and 2.0 respectively.

## Mixer gain

`audio.gain` defaults to 1 and accepts positive values below 4. At 2 or
above, the generator halves the normalized channel gains (including PCB
tables) and doubles the final volume multiplier before saturation. This
keeps the channel coefficients in unsigned Q1.7. The effective step is
1/64 in this range. Check the quietest channel after quantization and
check `snd_peak` with the actual MRA volume. Per-PCB multipliers still
have to fit the chosen range.

## Audio checks in `jtframe mem`

Generation and lint fail if an active channel's normalized gain truncates
to zero. The smallest nonzero gain is 1/128 (`0x01`). Omit `gain` to use
unity. In an `audio.pcb` table, set the corresponding entry in `pres` to
zero to mute an absent source. At least one source must remain active.

Each configured RC pole must produce a nonzero coefficient. At 192 kHz the
unsigned pole coefficient reaches zero at 48 kHz. Check component units
when the reported cutoff is unexpectedly high. Omit unused poles, or use
`{ r: 0, c: 0 }` as an explicit bypass slot in a switched `rc_en` bank.
An FIR must have at least one nonzero tap after Q15 conversion. Individual
zero taps and filters with zero DC gain are valid.

## AC coupling (`highpass`)

A channel can add one fixed high-pass pole to model an AC coupling network.
Use the effective resistance seen by the capacitor. The cutoff is
`1/(2πRC)`, with the same units and coefficient resolution as `rc`.

```yaml
- name: voice
  module: vlm5030
  rsum: 3.3k
  highpass: { r: 4.7k, c: 100n }
```

The mixer subtracts a one-pole low-pass output from its time-aligned input.
This stage follows the channel's RC or FIR filter and precedes gain and
clipping. It remains enabled when `rc_en` switches the low-pass poles.
Omit `highpass` to bypass it without additional hardware or latency.
Keep `dcrm` for unsigned sources that require centering.

## Switchable filters (`rc_en`)

`rc_en: true` makes a channel's filter switchable at runtime, modelling a 4066 that gates a cap in/out. It exposes a `<name>_rcen` game output and selects the pole by it: `rcen ? pole : 0` (0 = filter off). With `rc_en` the two-pole limit is lifted — list more poles and each pair becomes one switchable filter, with `<name>_rcen` widening to `[N-1:0]`.

```yaml
- { name: psga, rsum: 1k, rc_en: true, rc: [{ r: 1k, c: 150n }] }
```

Drive `<name>_rcen` from the relevant control bits (example in ddribble: YM2203 IOA[2:0] via the 4066 D5).
These cores use `rc_en`: `circus`, `comsc` (game module from `contra`), `cps1`, `ddrbl`, `mikie`, `mzone`, `nemsis`, `roc` and `sbaskt`. `roadf` and `track` include `sbaskt`'s `audio.yaml`, so their wrappers use it too.

With `JTFRAME_CLK48` the mixer runs on `clk48`, and the generated `game_sdram` registers `<name>_rcen` on `clk48` before it selects the poles, so the game can drive it from its own clock domain (for example from DIP switches in a 96 MHz core) without a long path into the filter multipliers. Without `JTFRAME_CLK48` the signal goes straight to the mixer.

### Complete example — ddribble SSG voices

Three SSG channels, each with a 0.15uF cap switched by one bit of the YM2203 port-A output:

```yaml
audio:
  channels:
    - { name: psga, rsum: 1k, rc_en: true, rc: [{ r: 1k, c: 150n }] }
    - { name: psgb, rsum: 1k, rc_en: true, rc: [{ r: 1k, c: 150n }] }
    - { name: psgc, rsum: 1k, rc_en: true, rc: [{ r: 1k, c: 150n }] }
```

The sound program enables/disables each cap by writing the YM2203 port A. Wire each `*_rcen` to its IOA bit — writing `1` switches the cap in (filter on), `0` switches it out (filter off):

```verilog
wire [7:0] ym_ioa_out;
jt03 u_ym2203( /* ... */ .IOA_out( ym_ioa_out ) /* ... */ );

assign { psga_rcen, psgb_rcen, psgc_rcen } = ym_ioa_out[2:0];
```
