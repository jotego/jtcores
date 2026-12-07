# jtframe_gated_cen during reset

`busy` stays high during the ROM download when a CPU waits for the SDRAM, and
the core is in reset then. The test checks that `cen` keeps pulsing during
reset, so chips that share it (like the YM2203 in combatsc) load their reset
values, and that `cen` stops while `busy` is high after the reset. The game
gets the reset through `jtframe_rsthold`, as in `game_sdram.v`, so the check
uses that reset. The reset is released at 24 different clock phases.
