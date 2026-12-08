# jtframe_fir

Checks that `jtframe_fir` computes `out[n] = sum c[k]*in[n-k]` for all 127
taps, with Q15 coefficients and 16-bit saturation, one sample every KMAX+4
clocks.

- `asym.hex`: 127 asymmetric coefficients with a nonzero last tap. Random,
  different left and right inputs are compared sample by sample with the
  convolution, which catches a wrong order, a dropped tap, a wrong output
  scale or swapped channels.
- `sat.hex`: two coefficients of 1.0 driven at full scale, so the output must
  saturate in both directions.
- `lp8k.hex`: `fir_192k_8k.csv` converted as `jtframe mem` does. Its DC gain
  must be 0 dB and a 12 kHz tone must fall below -40 dB.

`init.go` writes the three hex files.
