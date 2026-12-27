# FD1094 IRQ mode with nested interrupts

Run `source setprj.sh` at the repository root, then
`simunit-all.sh --only jts16_fd1094_ctrl`.

The test drives `jts16_fd1094_ctrl` with opcode fetches and interrupt
acknowledge cycles. Super Masters Golf (System 24) CPU B can take its vblank
IRQ inside the level-3 timer handler. Both handlers are encrypted for the IRQ
state, so IRQ mode must last until the RTE of the outer handler.

It checks a single IRQ and its RTE, a nested IRQ, an RTE outside IRQ mode,
and the cmpi.l codes that enter, leave and reset IRQ mode. The old
single-flag code fails at "inner rte keeps irq mode".
