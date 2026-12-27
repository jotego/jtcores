# jt7497

`hdl/jt7497.v` models the SN7497 synchronous 6-bit binary rate multiplier,
following the logic diagram of the TI data sheet SDLS130. Pole Position uses
it for the sprite zoom (one chip) and for the engine sound clock (two chips in
cascade).

## Model

The model is synchronous. Each `cen` is one period of the chip clock. During
a period the counter holds its value and the outputs show the pulse of that
period. The counter advances at the end of the period while `en_n`
(ENABLE IN) is low.

- Rate input B(5-j) fires on the counts whose j lowest bits are 1 and whose
  bit j is 0, so `rate` gives exactly `rate` pulses in 64 periods. Count 63
  gives no pulse.
- `z_n` (pin 5) is low on a pulse period, `y` (pin 6) is `~(z_n & unity)`,
  and `en_o_n` (ENABLE OUT, pin 7) is low when the count is 63 and `en_n` is
  low. Two chips cascade as in the TI application note.
- `clr` (CLEAR, pin 13, active high) resets the counter. It acts on the clock
  edge here, as the core samples it once per period anyway. On the chip CLEAR
  does not gate `z_n` (SDLS130 note B), and neither does the model.
- `strb_n` (STROBE, pin 10) high inhibits the rate gates, not the counter.

## Test

`test.v` checks the 64 rates against an independent model of the gates (the
pulse count and the exact pulse pattern), the TI function table, STROBE,
ENABLE IN, UNITY/CASCADE, ENABLE OUT, CLEAR and two chips in cascade.

## Resources

Stand-alone fit, Quartus 20.1.1, 49.152 MHz clock (20.35 ns), all ports on
virtual pins. Slack is the worst setup slack over the timing corners.

| device                    | logic   | registers | block RAM | setup slack |
|---------------------------|---------|----------:|----------:|------------:|
| Cyclone V 5CSEBA6U23I7    | 21 ALMs |         6 |         0 |    +18.1 ns |
| Cyclone IV E EP4CE22F17C6 | 16 LEs  |         6 |         0 |    +18.6 ns |
