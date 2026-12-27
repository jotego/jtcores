# blink_reset

Checks that `jtframe_blink` starts with the same phase after each reset. Without
a reset, the phase at the game start depended on how many frames had gone by
since the FPGA was configured, and flstory regression captures had two possible
sprite sequences. Each reset comes after a different number of frames, and the
`blink` sequence that follows must match the one after the first reset.
