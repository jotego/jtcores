# JTFRAME memory formal checks

Run from this directory with SymbiYosys, Yosys with Slang and Bitwuzla on PATH.
Tested with OSS CAD Suite 2026-12-19.

    sby -f -j 6 memory.sby

This runs 14 induction tasks and 14 cover tasks, including simultaneous
refresh credits and completion in both clock modes.
For a single configuration use e.g. `sby -f memory.sby ctrl1_prove ctrl1_cover`.
Check each task's PASS or FAIL file for the assertion locations and VCD paths.
Induction covers unbounded runs. Cover only establishes reachability within
36 steps. Cover witnesses at a module boundary may include arbitrary responses.

## Scope

All synchronous reset inputs start asserted. Later resets are allowed.
The download queue uses the DUT's initial values instead. Inputs are free
except for the constraints listed below.

| Task prefix | Configurations and properties |
| --- | --- |
| arb | Eight ports, lowest-index priority, stable ownership through stalls, command and response routing. Fixed priority does not guarantee fairness. |
| flush | Two mask sets including overlapping destinations and direct completion. Pending bits, launch order, accumulation of partial acknowledgements and delayed completion. Repeated pending pulses from the same source coalesce. |
| ctrl | Default and 32-bit big-endian with 32-byte blocks. Mutually exclusive operations, write and tag controls, dirty victim and dirty flush paths, request stalls and terminal scan positions. Tag and RAM responses are symbolic. This does not prove end-to-end memory coherence or data ordering. |
| slot | Three slots with a 16- or 8-bit writer, and six with two 16-bit writers. Priority, handover, stable stalled commands, address, data and byte enables. |
| rom | Default block cache at 8, 16 and 32 bits. Line address, request on miss, local data selection and assembly. No external ROM model or large-cache path. |
| download | Default SDRAM path after address mapping. Depth, order and payload through simultaneous push/pop. The producer must never push a third byte without a pop. No PROM or header mapping proof. |
| refresh | HF and LF with nine credits per period. Grant only on request while idle. Checks phase, commands, grant, counter saturation and concurrent updates. Start may be high on reset release. |

## Refresh collision

The debt check requires old count + 9 - 1 when a rising start coincides
with completion, outside saturation and without carry. The counter saturates before subtracting a completion when help or
carry is set. Run the full controller regression
from the JTFRAME directory with Icarus Verilog:

    out=$(mktemp)
    iverilog -g2012 -Iver/inc -s test -o "$out" ver/sdram/sdram64_rfsh_prog/test.v hdl/sdram/jtframe_sdram64*.v
    vvp "$out" +check_debt

At cycle 36845 the HF controller has 25 pending refreshes. The following
sample must report 33. The old implementation reported 24. The stimulus uses programming writes,
then gaps, with refresh edges spaced 6144 cycles apart. The standard
simunit run retains its original stimulus.
