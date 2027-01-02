# MiSTer rotation and DDR writes

From the repository root, run `modules/jtframe/target/mister/ver/hdmi_ddr/run.sh` with Verilator.

The rotation test tracks the last completed frame using the buffer indices on DDRAM_ADDR and FB_BASE. It covers repeated output frames, skipped input frames, coincident VS and VBL edges, transitions to and from low latency, and 3,000 refreshes at 60 Hz with a 54.878 Hz source.

The DDR test counts accepted writes at the memory port. It stalls the last beat for four clocks and checks normal completion, reset earlier in the burst, and reset on the stalled beat. The terminator must preserve the address and burst length and mask the bytes of replacement writes.

These tests use Verilator because the MiSTer sources reference declarations later in the module. The DDR test also allows procedural assignments to nets as accepted by Quartus.
