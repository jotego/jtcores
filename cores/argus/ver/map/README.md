# Background map datapath

The schematic suggests a vertical mirror spanning eight consecutive 16 × 16 tiles. ROM15 D7 reaches IC21.4. When IC21 Q1 is high, three XOR gates in IC22 reverse ROM11 A1–A3. IC51B holds that flag for the next stage, where IC15A combines it with the tile flip bit. IC17 then inverts the row within the pattern. With the proposed byte phase this maps row `y` to `127 - y` inside one 16 × 128 block. It preserves any flip specified by the individual tile by composing the two transformations.

## Boundaries of the model

* `ly` starts at the outputs of IC62. The isolated address test can stimulate the top bit independently. On the board, r3072 joins IC63.10 and IC63.13. The existing links carry IC83.3 to all eight Y XOR inputs. IC56 and IC55 store separate vertical offsets from the CPU data bus. IC23/39 address the map and IC54/53 address the RAM layer through the display side of IC126. IC39 carry and IC70 Q feed IC22 pins 1 and 2. Their XOR drives ROM15 A2. IC35 outputs 2 and 3 clock the low byte into IC56 and VD0 into IC70 respectively. `map_we` and `map_high_we` represent these rising edges. Each write preserves the rest of the nine-bit scroll value.
* All eight ROM15 data bits reach IC9. D0–D3, D6 and D7 also reach IC21. IC48 Q4 clocks IC9. Q0 then clocks IC8 and IC21 together. IC8 drives ROM11 A4–A11 in ROM15 data order. IC21 drives A12–A14. D3 passes through IC9.2, IC8.3 and IC8.2 to ROM11.3 (A7). D6 passes through IC9.16, IC8.17 and IC8.16 to ROM11.21 (A10). The destination of D3 captured in IC21 is unknown. The bench assumes IC21 clear is inactive. The operator found D4 at IC9.18 and D5 at IC9.4. IC8.19 reaches ROM11.25 (A8) and IC8.5 reaches ROM11.24 (A9). The repeat readings and operator notes resolve the earlier conflicting identification of ROM11.25. The bench reads the complete low byte at the ROM11 socket. The streamed test derives both A0 inputs from the measured phase circuit below.
* ROM11 D0–D3 pass through IC37 and IC49 to IC69. IC37 also sends D0–D7 to IC36 pins 7, 13, 8, 18, 3, 17, 4 and 14 in that order. The repeat measurement confirmed the D5 link from IC37.16 to IC36.17. ROM11 D4 and D5 reach IC37 pins 3 and 17 and also feed the tile flips at IC50. D6 and D7 select a bank through IC50 and IC35. The bench drives all these signals from a single byte, `tile_data`.
* IC11 pins 15, 12 and 9 provide X3, X2 and X1. The outputs cover pattern A0–A14 and the two bank select inputs to IC35. The pattern byte is read at the generated address and IC11.6 supplies X0. IC20C combines this phase with the horizontal inversion captured by IC49 from IC5A. The gate test checks that all four pattern ROMs share the same address lines and compares the registered code with A7–A14 at ROM12.
* IC33 holds pixel data. IC69 combines a selected nibble with four color bits. The bench checks A0–A7 at IC80 while the map owns the palette bus. It omits tri-state arbitration, the other layers, the DAC and RGB output.
* The FPGA uses one clock with enables. Simultaneous captures use the preceding register values. The test primes the physical registers with zero before comparing settled values. It does not derive propagation margins or prove the capture schedule.

## Continuous map fetch

IC57 and IC58 hold the low and high bytes of the X offset. The rising edges of IC35 pins 4 and 5 update them independently. IC24, IC40, IC25 and IC41 add the raster position. IC11 and IC12 latch the sum. In the streamed test, IC83.3 and IC83.6 follow the same input at IC83.2 and IC83.4. The common Y net from IC83.3 also reaches IC47.2. The test assumes IC83.11 follows the same input through IC83.13. It complements the input row on reverse passes to compare the same map locations. The gate test drives the counter pins with H0–H7 during the raster pass. IC153 and IC154 combine those bits with IC83.11. The first seven results reach both pairs of adders, IC24/40 and IC142/157. IC40.11 and IC157.11 share an input, but it measured open to IC154.11. IC25.6 also measured open to IC147.11. IC25 and IC41 share one extension input for bits 9–15, isolated from ground. IC137 inverts H8 for IC25.6 and IC156.6. IC139 and IC155 select HX7 from IC154.11 while H8 is high and HX6 from IC154.3 while H8 is low. Continuity from IC139.13 to IC154.3 confirms the second branch. Both HX bits include the XOR with IC83.11. The selection serves BG0 and BG1.

IC139 pin 11 drives the seven upper adder inputs on IC25 and IC41. It computes HX8 AND HX6. Before adding the scroll register, the forward position is H + 128 for H128–191 and H − 256 for H192–511. The reverse position is 127 − H for H128–191 and 511 − H for H192–511. The position thus advances from 255 to 256 across H511 to H128 in forward scan, and from 0 to −1 in reverse. The discontinuity falls at H192 during horizontal blanking.

Continuity confirms all eight outputs of IC12 at ROM15 A7–A14. The address of an index byte is the concatenation of X15–X4, Y8–Y7 and the byte phase.

The gate test requires the phase connections in the exported schematic. IC128.9 feeds IC105.12 and IC122.10. IC105.13 is high. The test uses a common clock and assumes IC122.9 is low. IC20 normalizes X0–X2 for scan direction. The middle bit drives A0 at both ROM15 and ROM11. IC67 decodes the three bits. IC48 samples Y2, Y6, Y4, Y0, Y0 AND Y2 and Y4 AND Y6, in order, using the active-low outputs of IC67. The last two functions use IC106. The destination of Q2 remains unknown. The following phases refer to rising edges modulo eight pixels.

| Phase | Registers | Effect |
| --- | --- | --- |
| 0 | IC37, IC36, IC50, IC51 | Hold the new attribute, transfer the previous code and capture the flips and bank |
| 2 | IC9, IC49 | Capture the low index byte and the previous attribute's color and X inversion |
| 4 | IC9, IC8, IC21 | Transfer the preceding low byte and sample the high index bits |
| 6 | IC37 | Capture the next code |

IC33 samples a pattern byte for each pixel pair. The stream follows the measured connection from IC5.3 through IC52.13. The isolated address test overrides the inverter input without driving the rest of X_REV. The settled palette sample at IC80 corresponds to the map position eleven pixel clocks earlier. The streamed comparisons start at H219, after the H192 address step. The ROM-free BG0 test primes the pipeline with H480–511 at constant Y, then checks the index column and palette over H128–511 including the horizontal reload. Around the H192 step, it evaluates H200–208 from the separate low and high index captures and the later descriptor, pattern and palette captures. The direct eleven-pixel lookup covers the settled portions.

The schedule fits the data with either scan direction. Equivalent decoder pin permutations can give the same edges. The measurements identify both A0 sources and all six input functions of IC48. The exact chip enables still need physical checks. In the isolated gate tests, `scan_x[7]` supplies the already selected bit at the adder input. The streamed and timed tests exercise the measured selector. The synthesizable `jtargus_bg0` assumes combinational ROMs and clock enables. A synchronous memory interface will need explicit latency compensation.

## Reproduction

Source `setprj.sh` from the repository root. The first two commands run without ROMs. The gate tests export the unified KiCad netlist. They use Python 3 and Verilator with timing support. The short four-state timing experiment uses Icarus Verilog.

```sh
simunit-all.sh --only jtargus_map
simunit-all.sh --only jtargus_bg0
cores/argus/ver/map/gates.sh
cores/argus/ver/map/gates.sh --rom
cores/argus/ver/map/gates.sh --full
cores/argus/ver/map/gates.sh --timing
```

The netlist includes inferred connections. It supplies register inputs, clock connections, XOR gates, adders, multiplexers and observation points for the structural reference. The exhaustive test covers 65,536 pairs of index bytes, 65,536 code and attribute combinations and 2,097,152 combinations of line, offset, scroll high bit, polarity and flips. It also checks 32,768 combinations of byte, color, tile flip, block inversion and pixel phase, then exercises 1,024 overlapping capture patterns.

The optional test reads `ARGUS_ZIP` or `$MAME_ROMS/argus.zip` and verifies file sizes and CRCs. The working assignment uses ag_15 for the index, ag_16 for descriptors and ag_13, ag_14, ag_11 and ag_12 for pattern banks in logical order. Sticker numbers alone do not establish which image is in a socket. The stream reads all three ROM stages at the addresses issued by the circuit. An independent direct lookup supplies the expected palette address. The short run covers the first and last row of each 128-row group across all 65,536 X positions in both directions. The full run covers all 512 rows, giving 67,108,864 comparisons. The ROM-free BG0 test uses synthetic byte patterns, single-byte scroll writes, both directions and pauses of the pixel clock.

Only two bytes differ between the halves of ag_15. Offset 0x26A2 contains 0x40 versus 0x42 at 0x66A2. Offset 0x3697 contains 0x00 versus 0x03 at 0x7697. Those differences change 4,046 palette indices across columns 1236 and 1746 when comparing corresponding halves. A14 therefore affects the result even though most columns appear mirrored. This comparison alone cannot establish the contents of the physical EPROM.

IC11 pins 5, 2, 19 and 16 drive ROM15 A3 through A6 in that order. IC11 and IC12 share the clock at IC48.9. IC11.11 measured open to IC48.12, ROM15 A0 to IC48.12, ROM11 A0 to IC48.2 and IC33.11 to IC48.7.

## Timing experiment

The `--timing` run drives the EPROMs from the structural model at 6 MHz. It assumes 20 ns at the 273 and flip-flop outputs, 30 ns at the 174 outputs and 10 ns per XOR, AND or added inverter. IC11 and IC69 share a clock edge. Each counter output changes 20 ns after the rising edge, giving the XOR and carry chain about 147 ns to settle before the next capture. From H128 through H479 the test checks the captured column and row at ROM15, including the porch and carries across the 16-bit wrap in both directions. Palette comparisons cover H224–479. The test adjusts X scroll to keep the same map positions as before the HX6 connection was identified. Continuity confirms IC20.6 to IC52.1 and IC52.2 to IC33.11. The direct path measured open. The timing model clocks IC33 through this 74LS04 inverter and also tests a bypass as a negative control. The cycle-level model checks both polarities and uses a byte enable for capture.

Each trial compares the same 16,384 palette samples in both scan directions combined, including the D7 region, both columns affected by A14 and the end of the map. With equal inertial delays of 100, 150, 200 and 250 ns for all ROMs, the inverted clock gives zero mismatches. The direct clock gives 3,960 in each case. At 150 ns, adding the same 10 ns to the direct clock or removing it from the inverted clock leaves those counts unchanged. At 300 ns even the inverted clock produces errors.

The ordinary delay model holds old data until the new byte arrives. Two additional trials allow the pattern ROM output to become unknown after the address changes. With 150 ns access, a 9 ns hold leaves the sampled nibble uncertain. A 13 ns hold gives the expected pixels. This sensitivity follows from the assumed 10 ns between the address transition and the clock at IC33. Neither the device timing nor setup and hold margins have been measured. A hold test setting of zero disables the unknown interval.

The final three trials compare the measured source with a tile-only override at IC52.13 through the measured inverter to IC5.12. The reference high bytes of ROM15 all have D6 clear. Inverting the tile flip alone therefore produces the same samples as inverting the XOR of that flip and the block flag. Forcing D6 high in every high byte during the read simulates a horizontal reflection within each 16-pixel column. The expected address uses the original row at X XOR 15. With 150 ns access, using only the tile flag now gives 7,618 incorrect palette indices out of 16,384. Using the combined flag gives zero. This distinguishes the models under the reflection hypothesis. The response of the board to the unused input combination remains untested.

The pixels alone do not settle every clock connection. For example, substituting Y4 for Y2 at IC106A can change a second capture of IC9 after IC8 has already taken its value. Both versions give the same pixels in the tested windows. The continuity measurements distinguish these choices and confirm Y2 at IC106.1.

## Horizontal address logic

IC5A combines the horizontal flip held at IC50.12 with IC51A Q at IC51.5. IC5.5, IC5.10 and IC49.13 connect to its output. IC49.12 feeds IC20.9. IC20.10 connects to IC11.6 and IC20.5. The selected nibble therefore follows the same inversion as the two pair address bits, delayed by the capture at IC49. IC5C drives A0 at ROM17.10 and IC5B drives A1 at ROM17.9. IC5D drives A6 at ROM17.4. Its input at IC5.13 comes from IC11.15. Continuity places IC5.12 on IC52.12, the inverted output from IC52.13. IC5.12 measured open to IC5.1, IC5.2, IC5.3, IC20.2, IC51.6 and +5 V. The operator found no continuity from IC4.2 or IC4.3 to any IC5 pin. IC52.13 measured continuous to IC49.13, completing the path from IC5A.

ROM15 pin 18 (D6) feeds IC21.11 and IC9.17. IC21.10 drives IC51.2. The operator also found ROM15 pin 15 (D3) at IC21.6, which shares a trace with IC9.3. IC51 pins 3 and 11 share IC48.5 with IC36 and IC50. When the register strobes coincide, IC51 captures the previous D6 and D7 from IC21. The test exercises all 128 combinations of the three position bits, D3, D6, the tile flip and the remaining external control at IC5.12 (`half_xor`).

D6 of the high index byte is zero throughout the reference image. With the proposed byte phase this keeps IC51A Q low. Changing only the D6 source to the low byte inverts A0, A1 and the nibble selection for 8,038 of the 16,384 index words. This changes 20,020 of the 26,624 palette indices in the D7 sample and 27,729 of the 131,072 descriptor samples. The isolated ROM comparison supplies an independent stimulus through IC52.13 to set the tile flip value at IC5.12. This reproduces the reference addressing. Holding IC5.12 low instead changes the pattern address for 2,588 of the 131,072 descriptor samples. The byte changes in 1,578 cases and the selected palette index changes in 1,058. None of the 26,624 pixels in the D7 sample exercise a horizontal tile flip. These experiments establish the coverage of the test. The phase of ROM15 A0 follows from the measured wiring.

## What to check on the PCB

Each half of ag_15 contains the same 13 high-byte D7 flags in columns 393–402. Reversing the blocks changes 21,176 of 26,624 logical palette addresses in one half. Across the 20 internal boundaries above or below a marked block, 175 of 320 adjacent pixels have matching palette addresses with the reversal, compared with 8 without it. This agrees with the byte phase found by tracing the board. MAME's `get_bg0_tile_info` uses the low three bits of the high index byte and ignores D7. This difference concerns background content, independently of sprite timing.

The measured path through IC37.9 and IC49.3 places ROM11 D2 on PA6. IC37.12 and IC49.4 put D1 on PA5. This resolves the 1,024 mismatches in the D7 sample. The bench also checks one pixel for each of the 131,072 descriptor positions across both halves of the index ROM. The vector test isolates the capture order. The continuous test also checks the modeled address path. The physical socket assignment needs independent evidence.

IC36 pins 6, 12, 9, 19, 2, 16, 5 and 15 drive A7–A14 respectively. The two early readings from IC36.15 to ROM12.26 conflict with the separate measurements of ROM12.26 and ROM12.27. Follow-up readings confirm IC36.5 to ROM12.26 and IC36.15 to ROM12.27. The operator also found continuity from IC36.5 to ROM16.26 and an open to ROM16.27. These connections preserve the linear order of the pattern code.

The isolated vector test loads IC37 with the code and then the attribute. At the second edge IC36 captures the previous byte while IC50 captures the bank and flips. IC49 must see the attribute for the tested schedule to work. Sampling it on the same edge as the second IC37 capture instead produces 128,370 incorrect color indices in the 131,072 samples. IC49.9 measured open to both IC33.11 and IC48.7. IC48.14 measured open to both inputs of IC106A. IC48 Q3 (pin 10) clocks IC49. Both A0 lines share IC20.3 with IC67.2. The remaining timing uncertainty is the margin at the real devices.
