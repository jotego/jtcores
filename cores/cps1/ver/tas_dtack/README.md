# CPS1 TAS and memory acknowledgement regression

Run with `simunit.sh --run cores/cps1/ver/tas_dtack` after sourcing
`setprj.sh`. The fx68k executes consecutive `tas.b` instructions on both byte
lanes of work RAM and video RAM. The real CPS1 memory requesters, the jtframe bank 0 slots
(the instance `init.go` takes from the SiDi128 wrapper that `jtframe mem` generates
from `cfg/sdram.yaml`) and the SDRAM controller/model, or video RAM,
perform the accesses. The test checks the TAS
strobe/DTACK gap, the write acknowledgement, SDRAM slot acceptance, the
unchanged byte, and the following CPU readback.

The test initializes SDRAM and VRAM directly and `init.go` adds `SLOT0_ERASE(0)`
to the bank 0 instance to keep startup short. It does not replace testing
arbitration, all memory response delays, or a complete game.
