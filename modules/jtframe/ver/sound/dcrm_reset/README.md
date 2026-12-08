# jtframe_dcrm reset

An unsigned channel, like a PSG or a DAC latch at 0x80, has a DC level during
reset. The DC removal must start settled at that level, so its output stays at
zero when the reset ends instead of jumping and decaying (a start-up pop). A
later step must still go through.
