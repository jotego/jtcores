# Pole Position video

Video board, sheets 10B-15B: sync chain, alpha layer, background (view), road
generator, sprites and colour mixer. `hdl/jtpole_video.v` instantiates the
layers and aligns them. Item numbers refer to `doc/mame-diffs.md`.

## Sync chain (`jtpole_video`)

Sheet 11A, custom 07 2F. `hdump[0]` is 1H and `vdump[7]` is 128V. H counts
0-383 and V 0-263 at 6M: 6.144 MHz/384/264 = 60.606 Hz.

COMPBLANK is 256H sampled by 16H (LS74 2E), so the picture shows while H is
16-271 and pixel x of the MAME screen appears at H = x+16 (`HDLY`). V blanking
follows MAME (visible lines 16-239). The positions of HSYNC and VSYNC inside
custom 07 are not documented: they sit in the middle of the blanking (HS
320-352, VS from line 258).

## Alpha and background tiles (`jtpole_tiles`)

Alpha uses sheet 13A, ROM 7N; background uses ROM 6N. Both layers use the
same word format: code = {CHA14, CHA7-0}, colour = CHA13-8. The ROMs are
addressed by {code, H half, 4V, 2V, 1V} and custom 02 8N shifts both 2bpp
streams out. Here the two halves come in one 16-bit word (gfx_sort hvvv): low
byte = left four pixels, high byte = right four pixels. In each byte, pixel n
uses bit 7-n as pen bit 1 and bit 3-n as pen bit 0.

CHACL (sheet 13A): the LS273 7L, cleared by CHACL, holds CHA14 for A12 of the
view ROM 6N, so CHACL=0 clears bit 8 of the background code. CHA14 for A12 of
the alpha ROM 7N comes from 5T, which is never cleared. The alpha colour is
cleared by CHACL as in MAME (item 11). `code8_en` and `pal_en` gate code bit 8
and the colour of each instance.

Pixel output: {colour, pen}, valid `TDLY` pixel clocks after the map column x
was presented at `hpos`. `jtpole_video` aligns all layers on that delay.

## Road (`jtpole_road`)

Sheets 11B, 12B and 13A. Shown where 128V=1.

Once per line, before the picture starts:

- PROMs 2D/2C/2B, addressed by V, give the 12-bit modifier MVP. Adders
  3B/3C/3D add RVP and bits 11-3 address the road RAM. RCE latches the road
  palette, CHA3-0 (4K).
- The word at 0x380+V[6:0] is the 10-bit horizontal offset (RHP, 3J/3H).

Along the line, the road position is p = x + offset (x = screen column):

- Adders 3K/3L give the chunk p[9:3]. Bit 9 disables the ROMs (ROMEN): the
  control ROM 2L reads its pull-ups R41-R48 (0xFF) and custom 02 3N is
  disabled (pin 16), so the chunk is 0x3F with CARIN=1 and no steps.
- ROM 2L (control): LOAD puts bits 5-0 in LS298 5M/4M and bit 7 is CARIN.
  ROMs 2M/2N: one bit per pixel each, MSB first, through custom 02 3N. That
  pin 16 of 3N inhibits its outputs (no steps) is an assumption: it is
  grounded on 8N and driven by ROMEN here. 2N has weight 2, 2M weight 1. ROM
  2N is 4 kB: A11 = 64V | 32V.
- Each pixel shows R6-R1, then the LS283 4N/5N add the 2-bit step and the
  carry (step != 0 and CARIN = 0). The step for pixel k+1 is bit 7-k, so bits
  7-1 are used and bit 0 is never used (it is 0 in every road ROM). MAME uses
  bits 8-1 instead (item 3).

The fine part of the offset goes through the customs 03 on the PCB. The core
uses p = x + offset directly, as MAME does (item 5).

SDRAM: the PCB reads the road ROMs as the beam moves. Here a whole row of the
three ROMs (64 chunks, the row depends only on V) is copied to a double line
buffer during the line before it is shown. The buffers swap when `vdump`
moves to the next line. The renderer reads the buffer with no wait, so an
SDRAM delay can never change a chunk. The road RAM, offset and palette are
still read once per line at the PCB time.

If a row is still loading at the swap, it stops writing to the buffer and the
chunks not loaded keep the data of two lines before. The chunk already
requested to the SDRAM keeps its address and cs until its data arrive, so
late data cannot be cached under the address of the next row, which starts
after that. `misses` counts these rows (saturates at 255): debug page 0x61
(debug_bus=0x61) shows it in `st_dout`. Page 0x60 shows the sprite overruns.

Output: road colour PROM 4L address {palette, R6-R1}. pxl(x) is valid when
hpos = x, where hpos is the H count shifted so that x=0 is the first pixel.

## Sprites (`jtpole_obj`)

Motion objects, sheets 13B, 14A, 14B and 15A. 64 entries. POSI pairs at
object RAM word 0x380+2n, SIZE/DATA at 0x780+2n:

| word       | bits | field           |
|------------|------|-----------------|
| POSI[2n]   | 8-0  | Y               |
| POSI[2n+1] | 9-0  | X               |
| SIZE[2n]   | 15   | big (32x32)     |
| SIZE[2n]   | 13-8 | vertical size   |
| SIZE[2n]   | 7    | flip X          |
| SIZE[2n]   | 6-0  | code            |
| SIZE[2n+1] | 13-8 | horizontal size |
| SIZE[2n+1] | 5-0  | colour          |

Two line buffers (2149, sheet 15A, `jtframe_obj_buffer`): the line V+1 is
drawn while line V is shown, so the object RAM is read one line before the
picture. The buffers swap when LHBL falls, which also restarts the scan.

Match (sheet 14A): adders 10M/9M add V and POSI Y, the LS85 compare the sum
with the vertical size. The sum and the size address the scaling ROM 11N,
which gives the source line (halved for small sprites).

Draw: the source moves one pixel every two 12M ticks (custom 04 column
counters 16H\*, 8H\*, 4H\*, XOR flip X), 64 ticks for a big sprite and 32 for a
small one. ROM data goes through custom 02 13H and the colour PROM 12H, whose
output MP4-1 is written to the line buffer unless it is 15. The write address
(loaded with POSI X) advances on the ticks where the 7497 9K, loaded with the
horizontal size and cleared by SIZELD, pulses: sizex pulses in 64 ticks (item
6). That the 7497 count is 0 on the first written pixel is an assumption.

Custom 04 is undocumented: entries are scanned in order and every match is
drawn, later entries over earlier ones, as in MAME (item 7).

Timing in the core: each 12M tick takes two `clk` cycles, plus one `clk` per
sprite ROM word (every 8 ticks). The scaling and sprite ROMs are BRAM with one
clock of latency: no SDRAM wait, so the time is fixed. Per line (3072 clk):
5 clk per entry that does not match (320 for 64), 143 per big sprite and 75
per small one, so 19 big sprites fit, against 12 on the PCB.

The `BUDGET` parameter (ticks per line, 0 = off) can model the PCB limit of
768 12M ticks per line. `overruns` counts the visible lines whose draw did
not finish in time in the FPGA (saturates at 255).

## Colour mixer (`jtpole_colmix`)

Sheets 13A (5K) and 15B (8M, priority, palette PROMs).

- The background colour PROM 5K is enabled by 128V = 0. In the bottom half
  the road colour PROM 4L drives the same PIC4-1 lines.
- Alpha colour PROM 8M: 15 is transparent (LS20 9B).
- LS157 8C picks the sprite pixel MO unless it is 15. LS157 9C picks alpha
  unless it is 15.
- Palette PROMs 11E/11D/11C: A7 COMPBLANK, A6 128V, A5 alpha selected, A4
  sprite selected, A3-0 colour. A4 is set by an opaque sprite pixel even when
  alpha covers it (MAME item 9, the two PROM halves are equal in every set).
- Each PROM lookup takes one pixel clock: pixels come in at stage 0 and the
  RGB output is ready two pixel clocks later.

### RGB output stage

Each gun is the same circuit (sheet 15B):

- 82S129-type bipolar PROM outputs (totem pole) through 220, 470, 1k and
  2.2k ohm (D3 to D0) into the base node, with R63 1k from the base to GND.
- A 2N3904 emitter follower, collector at +5 V, R64 82 ohm to GND and R65
  82 ohm plus L1 in series to the connector. R103 is not loaded.

The base-emitter drop cuts the transistor off for codes 0 to 2. MAME's
`dac()` weights are linear and ignore it. For codes 4 to 15, the table in
`jtpole_colmix` is the DC emitter level from an ngspice simulation (2N3904
Gummel-Poon model, PROM high 5 V/50 ohm minus two diode drops, low 0.2 V/10
ohm), normalised between code 0 and code 15. It is a model, not a board
measurement.

Codes 1 to 3 do not follow the simulation, which gives 0, 0 and 7. A hard
cut-off is too radical: transistors conduct a little below the nominal
V_BE, PROM output levels vary between boards, and the monitor brightness is
set by the operator. These codes ramp from 0 to the code 4 level instead, so
that they stay distinguishable.

| code  | 0 | 1 | 2 | 3  | 4  | 5  | 6  | 7  | 8   | 9   | 10  | 11  | 12  | 13  | 14  | 15  |
|-------|--:|--:|--:|---:|---:|---:|---:|---:|----:|----:|----:|----:|----:|----:|----:|----:|
| SPICE | 0 | 0 | 0 | 7  | 24 | 41 | 61 | 80 | 100 | 120 | 142 | 162 | 188 | 209 | 233 | 255 |
| core  | 0 | 4 | 8 | 14 | 24 | 41 | 61 | 80 | 100 | 120 | 142 | 162 | 188 | 209 | 233 | 255 |

Other PROM models (MAME's TTL output values, or a worn PROM) change the
table by 6 counts at most, at code 3. The monitor load changes it by 1
count at most. The script that produced it is kept with the task notes
(`pole_npn_dac.py`); it drives libngspice through ctypes.

Scene simulations (`SIMSCENE`) keep MAME's linear weights, so that their
frames can be compared pixel by pixel with MAME's snapshots.
