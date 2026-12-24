# Text pixels and palette addressing

Run `cores/argus/ver/text/gates.sh --rom` with the project environment loaded. This exports the unified schematic and compares the gate paths with three synthesizable blocks. The optional ROM test uses the 16 KiB character image ag_10.bin as stimulus for the socket marked ROM14. Its contents and package on this board have not been read. Pin 27 is high in the schematic. The default gate test and simunit use synthetic data.

## RAM and attribute captures

The address multiplexers at IC43, IC44 and IC60 select BA0–BA10 during CPU access. In display mode IC59 sees five column bits from H7–H3, five row bits from V7, latched V6 and V5–V3, and H1 as the byte selector. Inversion applies only to the ten cell address bits. IC16 and the last section of IC43 qualify writes. IC78B inverts H2 from IC148 pin 13. H2 low selects the CPU address and H2 high selects the display address. The bench supplies IC16.2 and the flip signal on W2_1. IC4B buffers that signal for the address XORs and IC16B supplies the same polarity on DS5. The two sides of the address mux use different byte selectors in the sweep.

The logical RAM byte uses CPU data bit order at IC42. Assert `code_cen` for both captures by IC26. Assert `attr_cen` simultaneously with the second capture to transfer the previous code into IC27 and RAM bit 6 through IC29 to A13. Then assert `color_cen` for IC28. Its pins 3, 14, 11 and 6 take palette bits 0 through 3. Pin 13 takes bit 4 for horizontal reversal. All five inputs share the measured IC26 outputs at IC27 pins 4, 18, 14, 13 and 17 respectively.

IC30 captures the three row bits. IC46A combines latched attribute D5 from IC29 pin 15 with DS5 from IC16 pin 6. The result controls all three row XORs at IC15. IC14 pin 9 receives H1 from the same net as IC31 pin 2. Pins 10 and 12 share TROW. The gates give A1 = H2 XOR TROW and A0 = H1 XOR TROW, with TROW = DS5 XOR IC45 pin 12. IC29 Q0 drives IC45 pin 12. IC29 pin 3 shares TX6 with IC26 pin 17 and IC59 pin 14. IC29 samples attribute D4 directly from RAM at phase 7. IC28 takes the same bit from the IC26 output at phase 1. The capture test changes the RAM data between those clocks and checks both paths. IC1 captures the pattern byte. IC2 selects its high nibble for a low select and its low nibble for a high select.

## Physical data order and open paths

Following IC42 from Z80 D0 through D7 gives TX1, TX7, TX5, TX4, TX6, TX0, TX3 and TX2. IC29 pins 14, 11 and 13 therefore capture D5, D6 and D7. The test checks all three outputs at the shared capture edge. The destination of D7 remains unresolved.

A direct retest confirmed IC1 pin 15 to IC2 pin 6. Both IC27 pin 15 and the solder pad of ROM14 pin 3 have continuity to the same via. The gate comparison uses that connection for A7. Earlier end-to-end checks gave open readings on both sides. A subsequent measurement from IC27 pin 15 to the component leg of ROM14 pin 3 confirmed continuity.

## Capture sequence

IC31 pin 7 (Y7) feeds IC32 pin 12. IC32 pin 11 clocks IC27 and IC29 together. IC32 pin 9 shares the clock at IC3 pin 11. IC4D passes the pixel clock from IC128 pin 9 with its second input tied high. The bench supplies one stable sampling edge at each horizontal count.

| H modulo 8 | Rising edge | Value captured |
| --- | --- | --- |
| 5 | IC32.3 | IC26 captures the code byte |
| 7 | IC32.3 and IC32.11 | IC27 takes the previous IC26 value. IC26 takes the attribute byte. IC29 takes D4–D7 from the RAM bus. |
| 0 | IC32.6 | Registered Y0 clocks IC3A with D tied high |
| 1 | IC32.14 | IC28 takes bits 0–4 of the held attribute while H2 selects the CPU address |

The bench checks all 65,536 code and attribute combinations. After phase 7 the bench supplies the complement of the code. Sampling the live bus at phase 1 would give the wrong five bits in 63,488 cases. The RTL uses independent enables. The gate comparison derives the three strobes from IC31 and IC32. The sweep advances H2 and H1 together and holds the reversal control fixed across each row. The capture test checks both address bits continuously. Successive pixel pairs now select 0, 1, 2, 3 or 3, 2, 1, 0. The nibble control and the byte reversal must agree to mirror a whole row. Both use attribute D4 and DS5. IC16 pin 6 feeds IC14 pin 2 for the nibble selector. The sampling margins still need verification.

## Priority

Connect the combinational `map_addr` output of `jtargus_bg0` to `jtargus_priority`. The standalone `pal_addr` already includes the IC69 register.

At a pixel edge IC68 accepts a new character pixel. IC81 captures the previous one while IC69 and IC82 capture the current map and tile inputs. IC64 stores the priority decision on that same edge. An opaque character selects bank 3. With character pen F, an opaque tile selects bank 1. Two transparent pens select bank 0. IC95 and IC96 select the ten CPU address bits during a CPU access. The bench checks the unique enabled driver after settling, including CPU takeover and release. It does not test bus turnaround, SRAM write timing, object mixing or DAC output. When IC85 floats and the character is transparent, the board's pen level remains uncertain. The RTL falls back to the map and clears `pal_valid` for that sample. CPU addresses and opaque character pixels remain valid. The gate comparison excludes invalid samples.
