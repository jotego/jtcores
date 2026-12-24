# Object RAM output and write enables

Run `simunit.sh --run cores/argus/ver/objpair` from the repository root. Run `cores/argus/ver/objpair/gates.sh` to compare against the CPU schematic exported by KiCad.

The object pair test feeds all 65,536 pairs to the two latches for both FX states, changes the memory data after capture and checks the output through the next half-cycle. It also checks all 1,024 combinations of the write controls and pixel nibble. The gate check traces both banks through the physical IC pin permutations to CPU J2. Continuity confirms VL3 from IC105.9 to J2.30 and VL5 from IC92.9 to J2.34. In the FPGA block `drive[0]` and `we[0]` refer to bank A, bit 1 to B. Both flags are active high. Sample X0 on `cen` with the memory data valid for the low-to-high transition. The caller supplies IC106.2 as `inhibit`, IC19.5 as `keep` and IC27.5 as `qualify`. The timer bench checks the inhibit signal from IC88 pin 3. It falls at H138 on V500 and rises at H138 on V272 after wrap.

The schematic test sweeps 4,096 combinations of the counter bits, bank inhibit, row selection, horizontal window, delayed attribute, horizontal flip, clock and pixel nibble. IC51D and IC53B produce `qualify = X8 && LD1`. IC52D and IC27 produce `keep = !(X0 && ROW_SEL && !pos_window)`. IC88 pin 7 supplies the positive window to the position clear logic and pin 6 supplies its complement to IC52D.

With POS_CLK low and keep low, both active-low write strobes assert even when the two bus transceivers are disabled. SIP1 and SIP2 pull the data lines toward +5 V. Writing FF in this phase is plausible. IC53 pin 6 drives the active-low output enable at pin 22 of all eight SRAMs. IC53 inverts the same IC88 pin 3 that inhibits both transceivers. The test checks that enabled transceivers and active SRAM output enables never coincide for settled inputs. During the simultaneous write, /OE can be low. Actual data then depends on write priority, pull-ups and bus settling. The test does not model those delays or prove the stored value.

Only capture and the previous X0 state are qualified by `cen`. The selection of VL and the two pairs of controls are combinational. The test samples the second byte and the write controls before the next FPGA clock. It also checks rising and falling transitions while capture is disabled.

Qualify writes when connecting the block to memory. Reset initializes the FPGA latches and leaves the write equations active. On the board both 273 clear inputs are tied high. Output data before the first capture is unspecified.
