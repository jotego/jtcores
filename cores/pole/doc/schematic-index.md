# Pole Position schematic index

Schematic: `/gdrive/jotego/arcade/schematics/ATARI/Pole Position (SP-218 8th Printing) [Schematic Package] [English].pdf`.
A 5th printing in the same folder helps with unreadable nets. Render a sheet with
`pdftoppm -r 110 -gray -png -f N -l N`; use `-r 230` with `-x -y -W -H` for details.

Sheet = schematic sheet label, PDF = page number in the PDF file.

| sheet | PDF | contents                                                                                                |
|-------|-----|---------------------------------------------------------------------------------------------------------|
| 2A    | 3   | sit-down wiring: pedals, shifter, steering coupler, four speakers                                       |
| 3A    | 5   | coin door, utility panel, steering coupler PCB                                                          |
| 4A    | 7   | memory maps of CPU 1/2 (Z8002) and CPU 3 (Z80)                                                          |
| 4B    | 8   | CPU edge connector, power, RAM battery back-up                                                          |
| 5A    | 9   | Microprocessor A (Z8002 3A, ROMs 4E/3E = MAME `sub2`), PAL-1 5C, customs 10 at 4F/3F, NVI flip-flops 5A |
| 5B    | 10  | Microprocessor B (Z8002 4N, ROMs 4L/3L = MAME `sub1`), PAL-1 2N, customs 10, NVI flip-flops             |
| 6A    | 11  | Z80 7D, PAL-3 7C, ROMs 7H/7F, CMOS RAM 6116 7E, custom 08 at 8H, IRQ flip-flop 6C, watchdog LS161 6A    |
| 6B    | 12  | sound RAM (2x 2149), address mux, LS138 8D decoder, LS259 8E latch                                      |
| 7A    | 13  | CPU-board sync chain (custom 07 7M), SBCLK1/SBCLK2/SBCLR, SNDCS                                         |
| 7B    | 14  | WSG: latches, adders, wave PROM 11D, 4051, four 4066 gain stages                                        |
| 8A    | 15  | ADC0804 and pedal switches; system bus interface (custom 08 6H, LS109 6L); READY buffer 8F              |
| 8B    | 16  | customs 06 (9H), 51 (9M), 53 (9K); DIP switches; coin counters                                          |
| 9A    | 17  | customs 54 (9FA) and 52 (9E), their DACs and filters, speech ROMs                                       |
| 9B    | 18  | engine sound: latches, two 7497, counters, ROMs 12E/12F, R-2R DAC, filters                              |
| 10A   | 19  | sound output: four summing amplifiers                                                                   |
| 10B   | 20  | video edge connector, 24.576 MHz oscillator and dividers                                                |
| 11A   | 21  | video sync chain (custom 07 2F), LD/OLD/RCE/RHP strobes, COMPBLANK                                      |
| 11B   | 22  | vertical position PROMs and adders, VHP/RVP latches, custom 09 4D                                       |
| 12A   | 23  | video RAM decoder PROMs 6D/6E, playfield RAMs 4F/4E/3F/3E                                               |
| 12B   | 24  | road horizontal adders, road ROMs 2L/2M/2N, custom 02 3N, accumulators                                  |
| 13A   | 25  | alpha and background ROMs, custom 02 8N, background and road colour PROMs, customs 03                   |
| 13B   | 26  | motion object RAM (8x 2114), custom 04 7E                                                               |
| 14A   | 27  | match circuit, scaling ROM 11N, size 7497 9K                                                            |
| 14B   | 28  | sprite ROMs, custom 02 13H, sprite colour PROM 12H                                                      |
| 15A   | 29  | horizontal address counters, sprite line buffers (2x 2149)                                              |
| 15B   | 30  | alpha colour PROM 8M, priority muxes, palette PROMs 11C/11D/11E, RGB DAC                                |

Atari and Namco names for the same ROMs: table at `polepos.cpp:131-186`.

Board names used in the HDL: Microprocessor A (sheet 5A, Z8002 3A) is MAME `sub2`;
Microprocessor B (sheet 5B, Z8002 4N) is MAME `sub1`.
