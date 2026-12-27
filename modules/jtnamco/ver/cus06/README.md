# jtcus06 unit test

ROM-free test of the 06XX against the behaviour of MAME's `namco06.cpp`
(see `modules/jtnamco/README.md`). The clock pin is a `cen` pulse every 8
`clk` cycles.

- Dividers 1-7 in write mode: the first chip select edge comes on the first
  clock edge after the control write; /IO and /NMI then stay low for 2^(n-1)
  clock periods out of 2^n (three periods measured); R/W is low.
- Divider 0 releases /IO and /NMI at once and no pulse follows.
- Read mode: the first /NMI pulse is suppressed, the chip select is not,
  R/W is high, the second pulse has /NMI.
- Data reads: the AND of the selected chips in read mode, 0 in write mode,
  the control register with SEL=1.
- Write strobes only for the selected chips, one clock long, and none in
  read mode.

131 checks. Mutations of the RTL caught: no read stretch, divider reload off
by one, write strobes in read mode, R/W taken on the wrong half, AND
replaced by the last chip.
