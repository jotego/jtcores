# jtthundr_cenloop restart

`jtthundr_cenloop` instances leave reset at consecutive clock cycles, covering
more than one 32-clock period of the CPU rotor. The test checks that the main,
sub and MCU clock enables and the MCU bus selection follow the same pattern
counted from the reset release, including the first clock after it. Before, the
CPU rotor and the fractional counter ran through the reset, so the CPU phases
at the start of the game depended on how long the core had run before. This
made the regression captures of the thundr core differ from run to run.
