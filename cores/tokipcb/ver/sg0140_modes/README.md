# SG0140 fixed mode straps

This ROM-free test drives all four static `{pin 37, pin 36}` settings and
compares each wrapper output group against the corresponding standalone RTL.
It drives even the inputs to unselected modes and checks that their output
groups stay parked at their documented inactive values.

The sequence covers ABSEL opacity, priority, A/B color-latch timing and
clock enable; SORT48's slot progression, transfer limit, bank exchange and
read selection; VCHECK's DMA handshake, both write banks, vertical reverse
and invalid padding; and OHMAX's CHAR and HPOS latches, reverse and
descriptor presence. This tests static mode dispatch, not a reconstruction
of SG0140's internal circuitry.

From the repository root with the JTFrame environment set up:

```sh
simunit.sh --run cores/tokipcb/ver/sg0140_modes
```
