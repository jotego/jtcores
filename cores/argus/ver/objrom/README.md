# Object pattern ROM

Run `cores/argus/ver/objrom/gates.sh` from the project root after sourcing `setprj.sh`. The test exports the CPU schematic and follows the IC71 data pins through IC73. It traces the pattern number through IC75, the two bank bits through IC66, IC65 and IC108, the low address through the XOR gates, and each byte through IC63 and IC64 to IC58. It checks all 1,024 patterns, 256 counter positions and eight combinations of the two mirror inputs and the nibble selector. The ordinary simunit uses the same stimuli without KiCad.

The caller supplies the latched pattern number in `code` and the concatenated outputs of IC48 and IC60 in `dc`. Banks 0 through 3 are IC109, IC100, IC87 and IC74. Each 128-byte pattern stores the left half first. Each half has sixteen rows of four bytes. `x_rev` reverses the order of the eight bytes in a row and `y_rev` reverses the rows.

`byte_cen` captures the ROM bus. The selector after the register uses live DC0 XOR `swap`. When the result is low the high nibble appears on PX. The board measurement between IC62.13 and IC62.2 was open, so the two controls stay separate. IC65 Q0 and Q1 drive the X and Y mirror inputs. IC54 Q1 controls the nibble swap. All four EPROM chip enables are grounded. IC108 selects one output at a time. The bench supplies data valid before byte capture. IC47 pin 6 inverts DC0 and drives both IC63 pin 11 and IC50 pin 9. IC63 captures on each falling edge of DC0. The relative delays of the counter, ROM and clock path still determine which byte is stable at that edge.

## Row control

IC50 pin 8 drives the low Y counter enables, IC51 pin 9 and IC53 pin 13. When BYTE_CLK and DC1 through DC3 are all low, IC53 requests a reload of X. IC51 requests a reload of Y in the same interval if DC4 through DC7 are also zero. Otherwise the Y counter can advance on the X reload. The gate test follows IC47 over a full 256-count cycle, starting with the FF to 00 transition. It checks 128 rising edges at IC63 and X reload requests at hexadecimal counts 01, 11, …, F1. Y preload is requested only at 01. These are levels before the next counter clock. Clear and count enable can change the sequence on the board.

## Object list and image data

IC84 supplies the three low address bits to both IC71 and IC86. On the shared OBJ_CLK edge, IC99 samples active-low Y3 through Y6 and IC113A samples Y7. Their inverted outputs clock the destination registers. IC99 reset and IC113A preset and clear are tied high. IC114B pin 8 drives V_IN at IC86 pin 6 and IC107 pin 2 before the H3 and H1 sampling stages. The gate test drives both levels at IC114B for all 16 IC84 values. With V_IN high the resulting captures are as follows.

| IC84 low three bits | Decoder output | Inverted output | Destination |
| --- | --- | --- | --- |
| 3 | Y3 | IC99.3 | Y position in IC77 |
| 4 | Y4 | IC99.6 | X position in IC76 |
| 5 | Y5 | IC99.11 | Pattern attributes in IC66 |
| 6 | Y6 | IC99.14 | Pattern code in IC75 and previous IC66 outputs in IC65 |
| 7 | Y7 | IC113.6 | Color and priority nibble in IC54, plus two control bits |

IC66.12 carries attribute bit 0 to IC53.1. IC53 inverts it for IC39.3, the ninth X preload bit. IC28 carry drives both enables of IC39. IC40.14 supplies X parity to IC27.1.

IC47 inverts DC3 for IC49.11. Continuity confirms DC0 at IC49.6. IC49.8 goes low only at F7. IC51A inverts that result and IC52B qualifies it with the inverse of IC53.11. IC53.11 shares OBJ_CNT with IC58.8 and both count enables of IC84. IC47 inverts OC3, so IC58 stops IC84 at 7. The test drives all 4,096 pairs of DC and OC through the gates in the netlist. IC97 steps on IC84 carry at OC = F, or when DC = F7 and OC = 7.

IC51D and IC53B form DOT_GATE = X8 AND delayed LD1. IC39.14 supplies the live counter bit. IC66 and IC54 delay LD1. The test checks both IC27 inputs for all 512 combinations of counter bit and attribute byte. The adjacent IC53.5 input receives the bank inhibit from IC88.3.

The netlist test sweeps 256 list bytes through IC71 and IC73 to the X and Y counter preload inputs. For all 256 attribute values it checks that LD4 and LD5 reach the X and Y controls through IC66 and IC65, that IC54 copies the X control to the nibble selector and that LD1 travels through IC66 and IC54 to IC51 pin 13. It combines every fifth-byte value with every IC64 pixel nibble. IC54 pins 2, 10, 12 and 15 supply bits 4 through 7 in order. The expected byte is the low nibble of the list byte shifted left four bits, ORed with the pixel nibble.

For each of 4,096 cases the test drives complementary bytes through IC67 and IC78. It checks all eight SRAM data buses and propagates those bus levels directly through IC68 and IC79 to the IC105 and IC92 multiplexers. The test assumes ideal writes and reads and does not simulate storage. Their outputs reach VL0 through VL7 on the even pins of CPU J2 from 24 to 38. Different data in the two banks expose a reversed selector.

The checks evaluate settled values at the capture boundaries. They assume stable list data, a supplied V_IN level, enabled writes and valid readback. They do not establish the write window, counter reload sequence or display latency.
