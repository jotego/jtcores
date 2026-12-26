# OBJDMA U148 FPGA timing contract

U148B on sheet 14 uses only the asynchronous preset and clear of a 74LS74;
its D and physical clock inputs are inactive. The FPGA implementation uses
a small preset/clear adapter, instantiated as U148 in `objdma.v`.

This test compares the adapter with the literal LS74 model in the U148
configuration. It checks immediate output changes and retention after release
for legal, non-overlapping set and clear inputs. It also checks that a
stretched VCLK/RDCLK event samples an LS74 input only once.

The board has no deterministic reset in this use. The test establishes the
same initial state through the physical clear pin before comparison.
