# One-pole audio filter

Checks `jtframe_pole` as a low-pass and as a high-pass filter.

The internal state is `full_out` followed by `fraction`, the remainder of the
last division by `2^WA`. For each sample the state must move by exactly
`(2^WA-a)*(x[k]+x[k-1]-full_out)`. Keeping the remainder gives the filter unity
DC gain: a filter that drops it settles up to `2^WA/(2^WA-a)` counts of
`full_out` below its input and adds a DC offset to any signal.

- `*_exact` runs at the widths used in the cores with any input and
  coefficient. It checks the multiplier operands, that the remainder of each
  sample enters the next one, the bypass with `a==0`, the output and the reset.
  Sums are compared modulo the state width.
- `*_converge` runs at small widths, `WS=6`, `WA=5` and `WS=7`, `WA=4`, with any
  input and coefficient. No sum overflows. For each sample the state moves
  towards the input when they differ, does not go past it and stays put when
  they match, so there is no dead band.
- `*_cover` reaches the input from both sides and steps by less than one count.

Assumptions: the filter starts in reset, `sample` is never high for two cycles
in a row and `a` does not change in the cycle of `sample`. Cores that switch
`a` at runtime with `rc_en` can break the last one; that case is not covered.

The [unit test](../pole_dc/README.md) checks the settled level at 16 bits.
