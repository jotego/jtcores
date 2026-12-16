# Sega System 1 / System 2 core (jtsys1)

First target: Wonder Boy in Monster Land (`wbml`, `wbmljo` and the decrypted
bootlegs `wbmld`, `wbmljod`, `wbmlvcd`), which runs on the System 2 board.

Other games are selected with header registers (see `cfg/mame2mra.toml`):
- System 2 board: Tokisens, UFO Senshi Yohko Chan, Choplifter (unprotected
  sets), Wonder Boy (System 2). Row scroll for Choplifter and UFO Senshi.
- System 1 board (`sys1`): two VRAM pages (fixed layer on page 1, scroll
  layer on page 0, X scroll at FFC/FFD, Y at FBD), palette RAM with BBGGGRRR
  colours, no sprite X offset, MUTE not inverted, ROM banking by game.
- Z80 PIO boards (`pio`): port A to the sound CPU (ARDY drives its NMI),
  port B video control.
- 8751 MCU (`mcu`, Choplifter): see "MCU" below.
- Encryption: MC-8123, the 315-51xx chips (`jtsys1_crp2.v`) and the 315-50xx
  chips (`jtsys1_crpt.v`). Both modules are generated from the MAME tables.

## Sources

- Schematics of the 171-5303 board (System 2):
  - Shooting Master (600 dpi, 13 sheets)
  - Choplifter (300 dpi, 10 sheets)
  WBML uses the same board with the MC-8123 module in the IC90 pin header
  (sheet 3 of Shooting Master: "IC90 PIN HEADER (R) TYPE 14PX2").
- PAL dumps from MAME's `shtngmst` (315-5137 IC10, 315-5138 IC11) and
  `choplift` (315-5152 IC10) sets, decoded with `jedutil`.
- MAME `sega/system1.cpp`, `system1_v.cpp` and `mc8123.cpp` (copied here).
  The behaviour of the 315-5049 tilemap and 315-5025 shifters is not in the
  schematics and follows MAME.
- Die-level HDL models of the sprite chips 315-5011 and 315-5012 from
  ika-musume's ASIC_reverse (`Sega_315-5011`, `Sega_315-5012`, with the TTL bootleg replacement of the 315-5012 in its
  `resources` folder). See "Sprite chips" below.

## Schematic notes

8255 (IC146, Shooting Master sheet 8), I/O address 14-17:

| pin | signal  | use                                         |
|-----|---------|---------------------------------------------|
| PA  | SD0-7   | sound latch                                 |
| PB0 | COIN1   | coin counter                                |
| PB1 | COIN2   | coin counter                                |
| PB2 | REG CHG | ROM bank bit 0 (8000-BFFF)                  |
| PB3 | BNK CHG | ROM bank bit 1                              |
| PB4 | KILL    | screen blank                                |
| PB5 | PLYCHG  |                                             |
| PB6 | /PINT   | 8751 interrupt (not used by WBML)           |
| PB7 | FLIP    | through an LS04                             |
| PC0 | MUTE    | active low on System 2                      |
| PC1 | RAMBK0  | VRAM bank bit 0                             |
| PC2 | RAMBK1  | VRAM bank bit 1                             |
| PC6 | /RD     | sound CPU read of the latch (8255 ACK)      |
| PC7 | /NMI    | sound CPU NMI (8255 OBF)                    |

- I/O decoding: LS138 IC143 makes SW0-SW7 from AD2-AD4. DIP switch banks A and
  B are multiplexed by LS257 IC135/IC142 with AD0 (ports 0C/0D).
- VRAM: two 2064 (IC2, IC3) on a 16-bit bus (sheet 2), 8 pages of 2 kB.
- Tile ROMs IC4-IC6 (27256), one per colour plane, each feeding one 315-5025.
- The main CPU clock is the 20 MHz crystal divided by an LS161 reloaded with
  /M1 in the low bit: /5 normally, /6 during opcode fetches.

## Schematic findings applied

CPU bus (Choplifter sheet 1):
- 20 MHz oscillator IC31 into LS161 IC40, loaded with 1,0,1,/M1: /5, /6 in M1.
- VRAM halt: the falling edge of /VR (E000-EFFF, refresh not excluded) sets
  LS107 IC46b, which stops the LS161 (EP). A release pulse from the LS164
  IC42 taps (one slot every 4 pixel clocks) clears it. Z80 /WAIT is unused.
  No other memory or I/O region delays the CPU.
- IC10 pin 18 feeds IC42 with a pulse every 8 pixels (H[2:0]=7). The release
  taps QB and QF come at H[1:0]=1, one pixel before the CPU VRAM slot.

Video mixer (Choplifter sheet 6):
- PROM PR-5317 (IC37): A0 sprite transparent, A1 fixed transparent,
  A2-A3 fixed priority, A4 scroll transparent, A5-A6 scroll priority,
  A7 PLYCHG (8255 PB5). MAME ties A7 to 0.
- The PROM is disabled during H8 (horizontal blank) and during CPU palette
  accesses. Its outputs are then pulled high: the palette RAM takes the CPU
  address (the CPU access shows on screen) and no mixer collision is recorded.
  During a CPU write the RAM /OE follows the CPU /RD (high) and the LS245
  drives the palette data bus, so the output latch takes the written value.
  The System 1 board has the same circuit (Star Jacker 834-5191, sheet D-7/9:
  LS157 IC124, LS245 IC150, palette RAM IC151, LS175 IC152/153). Games that
  write the palette during the active display show short dots (about three
  10 MHz dots per access) of the written colour. Wonder Boy does this on the
  "CREDIT" screen: the "PLAYER1" colour cycle writes five palette entries,
  80 dots apart, on line 6, which MAME does not show.
- KILL (8255 PB4) only clears the RGB output latches (LS174). Sprites and
  collisions keep working.
- Colour DACs: 2k/1k/500/250 ohm binary ladders, linear output.

Sound (sheet 9):
- 8 MHz oscillator IC132, LS107 IC125: 4 MHz sound Z80, 2 MHz SN #1 (IC141).
- SN #2 (IC149) clock jumper: R4 2 MHz, R6 4 MHz, R5 8 MHz. The drawing note
  says only R5 is fitted, but the SN76489A is rated to 4 MHz and Guru measured
  4 MHz/2 MHz on a Choplifter board, so the core uses 4 MHz (as MAME).
- Each SN output has 100 ohm + 0.1 uF to ground. SN #1 only reaches the
  amplifier through the audio input of SN #2 (C9, R14 22k). SN #2 goes
  through C14, R12 12k and the 2k volume pot to the LA4460.
- MUTE: 8255 PC0 -> LS04 -> ULN2003 -> LA4460 pin 6 (PC0=0 mutes).
- Sound IRQ: LS107 IC133 set by an edge of V5 and cleared by /IORQ. The core
  keeps MAME's lines 32, 96, 160 and 224 (V5 rising edge).

Tilemap and sprites:
- VRAM words: code {D15, D10-D0}, colour D10-D5, priority D12-D11.
- Scroll/page values are VRAM words read by the 315-5049.
- Half-dot scroll moves the scroll shift clock by 100 ns.
- Sprite line buffers: 2148 256x12 banks swapped every line; each entry has
  the pixel, sprite number, half-dot bit and an opaque bit. X bit 0 shifts the
  sprite latch clock by half a dot.

Video timing (PALs IC10 and IC11, Choplifter sheet 1):
- 20 MHz crystal, IC32 74S112: 10 MHz and 5 MHz. The H counter (IC16, IC22
  LS669 and H8 from IC10) runs at 5 MHz: 000-0FF visible, 1C0-1FF blank,
  320 clocks per line. HSYNC is low for H=1CB-1E2.
- H8 clocks the V counter (IC17, IC23) and IC11: 00-FF, then 00-03 again, 260
  lines (60.096 Hz). Lines 00-DF of the second pass are visible. VSYNC on
  lines EC-EF, merged with HSYNC by an OR gate (IC11 pin 19).
- Main CPU /INT: IC11 pin 15 is low for the whole line DF. The acknowledge
  cycle does not clear it.
- FLIP (8255 PB7, through an LS04) makes the counters count down from 0FF and
  DF, so the chips see ~H and DF-V.

## Implementation notes

- Clocks: `JTFRAME_PLL=jtframe_pll5000` gives a 40 MHz core clock and 20 MHz
  clk24. The H counter runs at 5 MHz like the PCB and the video output at
  10 MHz with 512 pixels per line, because sprites and the horizontal scroll
  have half-pixel resolution. `jtframe_vtimer` reproduces the PCB counters:
  `vdump[7:0]` is the PCB V and `vdump[8]` marks the first 00-03 pass.
- Tilemaps use `jtframe_tilemap` (fixed layer) and `jtframe_scroll` (scroll
  layer) in real time, like the 315-5049. The VRAM video port is shared by
  the two layers and the register reads in turns. Half-dot scroll selects
  between the scroll stream and the stream delayed by one dot.
- The scroll registers are read during each line and applied from the next
  line start, so a CPU write takes effect in the middle of a frame, as on
  the PCB (the 315-5049 reads them from VRAM in real time; there is no
  frame latch on the board). The games checked write the scroll registers
  and the sprite RAM in the vertical blank (Gardia: sprite RAM on lines
  E1-ED, X scroll on line EE), so sprites and the scroll layer always come
  from the same frame. Sprites are drawn into a line buffer during the line
  before they are shown and there is no frame buffer for objects.
- Horizontal scroll offsets: System 2 uses t = 502 - reg and System 1
  t = 996 - reg (in dots, 512-dot line), MAME's values. With System 1 at
  997 Gardia drew the scroll layer one dot away from the sprites. Because
  Gardia scrolls one dot per frame, this looked like the sprites lagging the
  ground by one frame ("sprite off by one pixel" on MiSTer); with 996 Gardia
  matches MAME pixel by pixel, and Pitfall II (static scroll) matches with
  both values.
  MAME computes `((x - xscroll) / 2)` with C integer division, which
  rounds towards zero when x - xscroll is negative. Games with a small
  positive xscroll (Wonder Boy prototype `wboyu`, register 01E5) are then
  drawn one dot off MAME's own formula on those dots (the whole layer for
  `wboyu`, where xscroll = 513), so the core differs from MAME by one dot
  there. The PCB scroll counter has no such step.
- Sprites: the System 1 format (linear ROM addresses with a row stride,
  colour 15 end marker, pair collisions) does not fit `jtframe_objdraw`, so
  `jtsys1_obj` models the 315-5011/5012 pair and uses two
  `jtframe_obj_buffer` line buffers (even and odd dots).
  `jtframe_obj_buffer_rd` adds a `wr_old` output to read the previous pixel
  for the collision check. See "Sprite chips" below.
- Flip uses the flip inputs of the jtframe modules. V is moved by 20h so that
  the inverted V is DF-V. The even and odd sprite buffers swap their write
  addresses and the half-pixel scroll step goes the other way. The 315-5049
  takes the register addresses from the counters, so the scroll registers
  move to 784 (Y) and 7F6/7F7 (X), as in MAME. Forcing flip in simulation
  gives the exact 180-degree rotation of the normal picture.
- Mixer: the palette address register, the palette RAM latch and the colour
  PROM latch work on the 10 MHz edge, as on the PCB. The blanking signals
  are delayed by the same amount.
- The colour DACs are linear ladders, so the 4-bit PROM outputs go to the
  framework unchanged (`JTFRAME_COLORW` is 4). MAME uses measured,
  non-linear levels, so its colours differ slightly.
- Sprite collisions (32x32 bits) and mixer collisions (64 bits).
- MC-8123 decryption uses `cores/s16b/hdl/jtmc8123.v`. The key file is
  inverted when read. Key value 0 (FF in the file) means no encryption, so
  `enc_en` is cleared for those bytes.
- ROM layout: the offset table at the start of the header gives the start of
  each region. The PROMs come first, so their section always starts at 0.
- Bootlegs with separate opcodes (wbmljb, wbmlb, wbmlb2, wbmlbg, wbmlbge,
  wbmlvc, wbmlh) use 64 kB EPROMs with the opcodes in the lower half and the
  data in the upper half. The files are stored one after the other and M1
  selects the half.

## Water Match inputs

Each player has two joysticks and a TURN button (header bit `twin`, byte 11
bit 6). The left stick is in the upper nibble of ports 00/04, the right one
in the lower nibble, and the TURN buttons in bits 6 (1P) and 7 (2P) of port
08. The swimmer only dives with TURN at the start of the race: without that
button the sticks do nothing for the whole game. The right stick is mapped
to buttons 2-5 and to the right analog stick.

## Work RAM clear

The core clears the work RAM (C000-CFFF) while reset is high, as MAME
starts with it cleared. Water Match does not clear C000-C0FF and ignores the
coins while C0A0 is not zero. The test mode sets C0A0 to FF, so a reset
from the test mode would leave the game without coin inputs.

## DakkoChan House key matrix

Header bit `mjkey` (byte 12 bit 7). A rising edge of 8255 PB1 moves the key
matrix to the next of its seven rows. Port 04 reads the selected row as
~(1<<row) and port 00 the keys of that row (active low). The game polls
port 04 after its RAM check until the row it expects comes up, so the
missing matrix stopped it there. `jtsys1_game` drives the keys: only START
(row 4, bit 0) is connected now; a mahjong keyboard would fill the other
rows (MAME's KEY0-KEY6). MAME lists only the coinage DIP switches, so the
MRA gets the default DIP value that MAME reads (FE, FF).

## MCU

Choplifter (315-5151) and Shooting Master (315-5159a) have an 8751 at IC74
(Shooting Master sheet 3). `jtsys1_mcu` wraps `jt8051`; the program is the
`mcu` MAME region, a PROM BRAM at file offset `MCU_START` (0x2400, after the
place of the MC-8123 key, which these games do not have).

- 8 MHz clock (sound crystal). INT0 is the PAL IC11 /INT (line DF), INT1 the
  8255 PB6 (/PINT). Both are programmed edge triggered (TCON=05).
- T0 counts Z80 interrupt acknowledge cycles (TMOD=16, counter mode 2). The
  core stretches each INTACK to 15 MCU clocks so the timer samples it.
- P1.0 drives the Z80 /INT directly, P1.6 the Z80 BUSREQ, P1.4-3 select the
  MOVX space: Z80 memory, banked ROM (read only, ROM offset 0x10000+A), Z80
  I/O or nothing. P1 is FF after reset, so the Z80 is held until the MCU
  releases BUSREQ.
- The PLS153 IC50 and its LS161 sequencer make the Z80 bus cycles for the
  MCU. The core replaces them with a handshake: a MOVX access requests the
  bus (also when P1.6 is low), the MCU stops until the access is done, and
  the access then goes through the normal Z80 address decoder. The memories
  and I/O devices take their write data from the bus owner: during the
  title screens Choplifter's MCU rewrites the page, Y scroll and row scroll
  registers (VRAM E740-E7F7) every frame. Mode 3 selects nothing: those
  accesses read FF without taking the Z80 bus, so the idle loops of the
  firmware do not slow the Z80 down.
- Firmware (315-5159a): the MCU holds the Z80 while it checksums the Z80
  ROM (0000-7FFF and the banks), then waits for /PINT. A checksum error, or
  three frames without a Z80 interrupt acknowledge (T0), sets an error flag:
  the Z80 /INT pulses stop or a timer interrupt starts to corrupt the Z80
  RAM (C000-FFFF).
- Shooting Master light gun (`gun`): ports 10 (gun latch, bit 0 enables the
  trigger latch), 12 (trigger latch in bit 6), 18 (rotary switches, MAME's
  default 68), 1C/1E (X) and 1D/1F (Y), as in MAME. The coordinates come from
  `JTFRAME_LIGHTGUN`: X is the 5 MHz pixel. The gun board (Shooting Master
  sheets 11-12, a sub board on the Z80 socket) measures the position with
  the down counters of an 8253 at 1C-1F, so Y goes from F0 at the top to 11
  at the bottom, as MAME's PORT_REVERSE. Ports 0 and 4 read FF (no joystick).
  The same sub board has an 8255 at 10-13 that drives a printer and the gun
  shock solenoid. The core keeps MAME's simple latches for it.
- Shooting Master's MCU writes the work RAM (C080-C0FF, C180, C320, C4A0...)
  every frame: it runs part of the game. Its RAM check takes about 3500
  frames. START skips it, but it is only read between 256-byte pages, so it
  must be held (`ver/shtngmst/skip.cab`).

## Sprite chips (315-5011, 315-5012)

Derived from the die-level models and the Choplifter sheet 4/9 (IC127 is
the 315-5012 sequencer, IC111 the 315-5011 comparator/counter, although the
drawing swaps the two titles). The models were simulated with iverilog
together with a model of the board glue (PAL /DMA ON, LS161 X counter, line
buffers), and `jtsys1_obj` was compared with them dot by dot.

Sprite RAM is 16-bit wide on the PCB (IC70/IC78). Word 0 = top (low byte)
and bottom, word 1 = X and bank, word 2 = stride, word 3 = start address,
word 5 (bytes A-B) = the running ROM pointer, written by the chips.

All timing is in 5 MHz cycles:

- /DMA ON (PAL IC10 pin 16) goes low at H=1C1 and stays low until DMAEND.
  The 5012 starts at H=1C2. There is no other limit: a DMA that does not end
  within the line goes on in the next line, with the new V and the other
  line buffer bank, and that line does not start a new pass. A DMAEND in
  cycle 1C0 is ignored (the PAL sets /DMA ON again) and one in cycle 1C1
  loses the line pass.
- Line pass (/1LINE high): one cycle per sprite to read word 0. The 5011
  adds ~V to top and bottom: hit when top <= V < bottom. A hit takes four
  more cycles: word 1 (X into the LS161s, sprite number and bank into
  LS174/LS74 on /LOHP), word 2 (counter = stride), word 5 (counter +=
  word 5) and the write of the counter to word 5. MAME's
  `srcaddr += stride` before drawing each row is the same thing.
- Drawing: the counter drives the ROM address. It counts every second cycle,
  down when bit 15 is set (checked on every step, so crossing 8000 changes
  the direction), and SWAP = bit 15 xor ~CWEN picks the nibble: one pixel per
  cycle. Colour F (PTEND, IC103) ends the sprite: a hit costs 5 + p + 1
  cycles, p being the position of the F nibble.
- DMAEND: after sprite 31, or when the top byte is F0-FF (OBJEND, IC103
  LS20 on RO4-RO7). MAME only checks for FF. A hit on sprite 31 raises
  DMAEND in its write-back cycle but the sprite is still drawn.
- Frame pass (/1LINE low, PCB line 103 = `vdump` 103, the last blank
  line): five cycles per sprite, word 3 is copied to word 5. OBJEND also
  ends it.
- /OBJ (CPU access to the sprite RAM) resets the 5012 and forces DMAEND, so
  no more sprites are drawn until the next line start. The PTEND flip-flop
  is cleared by the delayed fsm3 signal, so an access at the end of the
  third or fourth cycle of a hit still lets that sprite be drawn (at the end
  of the third cycle without the write back; the PCB then writes the
  counter to word 0 of sprite 0 with an undriven bus, not modelled). The
  pixels drawn while /OBJ is latched low get their ROM address from the RAM
  bus on the PCB; the core uses the counter.
- Budget: about 320 cycles per line, minus 32 for the sprite scan. A line
  with N hits of P pixels needs 32 + N(6 + P) cycles.

Core implementation:

- `jtsys1_obj` runs these cycles on a virtual 5 MHz time line: it may lag
  real time while it waits for the SDRAM but it never runs ahead. Line
  starts are queued with the number of cycles still to run, and /OBJ is
  sampled at each 5 MHz edge into a 64-entry history that the engine reads
  for its own cycle. The line buffers swap when the engine reaches H=1C0.
  The ROM cache holds the current word and prefetches the next one. With
  20-35 clock SDRAM latencies the lag stays under 12 cycles and the output
  matches the chip models exactly. Beyond about 40 clocks the engine cannot
  keep up.
- The CPU sees the written-back pointers: the `oram` BRAM has a write port
  on the video side.
- The PAL is assumed to be the 315-5152 type (DMA only on lines 103 and
  00-DF). With the 315-5137 type the DMA also runs during the blank, which
  only changes collisions of sprites placed in the blank and the effect of
  CPU accesses there.
- Flip keeps the previous convention (the chip sees DE-vdump), which makes
  the flipped picture an exact rotation. The timing notes say the counters
  give DF-V, which would move sprites one line against the tiles.

Remaining doubts:

- IC103's first input looks like "RO0" on both schematic sets, but RO0
  would make Pitfall II lose its START sign: it parks unused sprites with
  top EF, which would end the list. So the core takes RO4 (F0-FF).
- The ROM latch (IC104 LS273) clock is not legible. The model draws pixel k
  in the k-th drawing cycle, which gives the MAME pixel order; a one-cycle
  pipeline difference would change the budget by one cycle per sprite.
- The 14-dot X offset of System 2 comes from MAME, not from the LS161
  pipeline. X wraps around the 256-entry line buffer like the LS161s; MAME
  clips at the right edge.
- Which PAL WBML has (IC10 not dumped).

## Not done yet

- Shooting Master: the light gun is wired (`JTFRAME_LIGHTGUN`) but untested
  on hardware.
- DakkoChan House: only START is wired in the key matrix (see above).
  Noboranka needs its own memory map and MCU interface.
- Choplifter (8751): validated up to the title screen (warm boot).
- WBML's IC10 PAL is not dumped. The 315-5137 and 315-5152 differ only in
  the DMA ON and /MUX1 outputs. The core does not use /MUX1 and takes the
  315-5152 DMA ON (see "Sprite chips").
- How /INT reaches the Z80 without the 8751 MCU is not in the drawings. The
  core holds /INT for the whole line DF, as IC11 does. A short interrupt
  routine can then take it more than once per frame (MAME clears it on
  acknowledge). WBML is not affected; check it for other games.
