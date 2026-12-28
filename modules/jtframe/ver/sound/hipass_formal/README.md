# High-pass audio filter

Checks `jtframe_hipass`. The internal state is `sout` followed by `fraction`,
the remainder of the last division by `2^WA`.

- `equ_exact` and `cvsd_exact` run at the widths of the `flstory` equalizer
  and the `narc` CVSD filter with any input and coefficients. They check the
  multiplier operands, that the remainder of each sample enters the next one,
  the limits of the input step and of the output, and the reset. Products and
  sums are compared modulo `2^(WS+WA)`.
- `converge` and `cvsd_converge` run at `WS=6`, `WA=5` and `WS=8`, `WA=4`. No
  product or stored sum overflows. With a steady input the state moves towards
  zero in every sample, does not cross it and stays at zero. The output has
  no DC offset.
- `cover` reaches zero from both sides and both output limits.

Assumptions: the filter starts in reset, `sample` is never high for two cycles
in a row and `a` does not change in the cycle of `sample`.
