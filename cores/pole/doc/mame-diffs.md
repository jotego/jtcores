# Where MAME differs from the schematic

MAME driver files copied in this folder come from `~/mame/main` at e5a5a102889.
Citations: `pp.cpp:N` = `polepos.cpp`, `pp_v:N` = `polepos_v.cpp`, `pp_a:N` = `polepos_a.cpp`.
Sheet names are listed in `schematic-index.md`.

Each item is either a MAME simplification or a point where the sheet suggests another
behaviour. Items marked *check* need a 230 dpi crop before they are trusted.

Owner decision (2026-11-28): the schematics take priority. Patch the MAME scene branch
when the patch is cheap; otherwise keep the tolerated differences listed here.

## Video

1. **Sprite line delay.** MAME adds 1 to Y (`pp_v:431`). The board draws into one line buffer
   while it shows the other (sheet 15A). Same picture for static data; the board uses the
   object RAM as it was one line earlier. `jtpole_obj` draws line V+1 during line V.
2. **128V and sprites.** MAME sets the palette bit once per sprite from its top line
   (`pp_v:438-439`) and says so (`pp_v:39-47`). The board applies 128V per displayed pixel
   (sheet 15B, palette PROM A6): a sprite crossing the horizon changes palette half way.
   *Followed by the core* (`jtpole_colmix`); MAME scene branch patched ("fix(polepos): sprite
   palette half follows 128V per line").
3. **Road shifter.** The inner loop runs `i` from 8 to 1 and tests `BIT(bits1, i)`
   (`pp_v:360-366`): bit 8 never exists and bit 0 is never used.
   *Resolved (track A, sheet 12B at 230 dpi):* custom 02 3N shifts the 2M/2N bytes MSB first
   (same pin order as 8N, where pixel 0 is bit 7) and LOAD reloads the LS298 accumulator 5M/4M
   at the same 6M edge. Pixel k+1 therefore adds bit 7-k, bits 7-1 are used and bit 0 is
   dropped by the next LOAD. The ROM data agrees: bit 0 is 0 in every byte of 2M and 2N
   (polepos and polepos2), while bit 1 is set in 875 bytes of 2M, which MAME's loop drops.
   MAME is one pixel late inside each chunk. `jtpole_road` follows the sheet and the MAME
   scene branch is patched (`pole-scene`, "fix(polepos): road step uses bits 7-1").
4. **Road outside the ROM.** With bit 9 of the X sum set MAME draws pen 0 (`pp_v:337-342`).
   *Resolved (sheet 12B):* the X sum bit 9 (ROMEN, adder 3K) drives /CS and /OE of 2L, 2M, 2N
   and pin 16 of custom 02 3N (tied low on 8N, so it is an enable). The 2L data bus has
   4.7k pull-ups R41-R48: the accumulator loads 0x3F with CARIN = 1 and gets no steps
   (*assumed:* that pin 16 of 3N inhibits its outputs; it is only known to be grounded on 8N).
   The road colour PROM 4L has the same value (15) at 0x00 and 0x3F in all 16 palettes, so the picture is
   the same. `jtpole_road` follows the sheet; the MAME scene branch is patched to pen 0x3F.
5. **Road chunks and fine scroll.** MAME builds 33 chunks of 8 pixels and shifts the line by
   `xoffs & 7` (`pp_v:329-333, 371`). The board delays the pixel stream by MUX2-0 in the
   customs 03. *Resolved as equivalent:* the road value at a pixel depends only on
   p = x + offset (chunk p[9:3], position p[2:0]) because the accumulator restarts at every
   chunk and the chunks run through the blanking too. `jtpole_road` computes p directly. The
   same holds for the background fine scroll (VSH2-0). The internal tap order of custom 03
   is not known, so the constant part of the delay is taken from MAME.
6. **Sprite zoom pattern.** MAME uses an accumulator, `siz += 1 + sizex` with carry out of bit
   6 (`pp_v:412-417`). *Resolved (sheet 14A at 230 dpi, TI SN7497 data sheet SDLS130):* the
   size is latched in LS174 9L by SIZELD; LS74 10B, LS00 8B and LS04 7C clear the 7497 9K for
   one 12M period on the rising edge of SIZELD; the 7497 runs on /12M with ENABLE IN and STROBE
   grounded, SIZE0 on pin 4 (B0, weight 1) up to SIZE5 on pin 3 (B5, weight 32), and Z
   (/SIZENBL) enables the write address counter. So the 7497 gives `sizex` pulses in 64 ticks,
   against `sizex+1` carries of MAME's accumulator, and the pulses follow the 7497 gates: input
   B(5-j) fires on the counts whose j lowest bits are 1 and bit j is 0. The width in columns is
   the same as MAME's for every size (big: sizex+1, small: 1+sizex/2) because the last pulse
   comes before the last write; only the choice of repeated columns changes. *Assumed:* the
   7497 count is 0 on the first written pixel (POSI X and SIZE/colour are one 32-bit read on
   sheet 13B, so SIZELD and HSET share a slot). On the chip CLEAR resets the counter but does
   not gate Z (SDLS130 note B).
   `jt7497` (jtframe) models the chip; MAME scene branch patched ("fix(polepos): sprite zoom
   follows the 7497 rate multiplier").
7. **Sprites per line.** MAME draws all 64 on every line. The board has 768 ticks of 12M per
   line and a big sprite takes 64, plus the scan itself: there is a limit, set by custom 04,
   which is undocumented. *Not modelled by default:* `jtpole_obj` scans the 64 entries in order
   and draws every match. The scaling and sprite ROMs are BRAM, so the draw time is fixed: each
   12M tick takes 2 clk cycles at 49 MHz plus 1 clk per sprite ROM word, an entry that does not
   match takes 5 clk, a big sprite 143 and a small one 75, out of 3072 clk per line. Up to 19 big
   sprites fit in one line, against 12 on the PCB. Parameter `BUDGET` (default 0 = off,
   768 = one PCB line) cuts the draw after that many ticks. The review measured the worst visible
   line of the reference scenes (polepos 1950 line 127, polepos2 3450 line 128): 21 sprites,
   3 big and 18 small = exactly 768 ticks, about 62 % of the FPGA line time. Both scenes still
   match with `BUDGET=768`. Visible lines that the FPGA cannot finish are counted in `st_dout` of
   `jtpole_video`: debug page 0x60 (debug_bus=0x60). Page 0x61 counts the road rows that were
   not loaded from SDRAM before their line (doc/video.md, road section).
8. **Raster effects.** MAME draws the whole frame from the RAM contents at the end
   (`pp_v:451-460`). The board reads the road and scroll data line by line while both Z8002 main
   loops keep writing them (usage study: `sub1` rebuilds the road tables about 1.4 times per
   frame). Tearing on the board that MAME cannot show.
9. **Alpha palette bank.** Alpha over a sprite addresses bank 3 instead of 2 (`pp_v:48-51`).
   *Checked:* palette entries 0x20-0x2F equal 0x30-0x3F and 0x60-0x6F equal 0x70-0x7F in the
   polepos and polepos2 PROMs. `jtpole_colmix` follows the board.
10. **Customs 03, 04, 09** are not emulated as devices; MAME reproduces their effect.
11. **CHACL and tile code bit 8.** MAME clears bit 8 of the alpha code and the alpha colour
    when CHACL = 0 (`pp_v:176-180`, stated as an assumption). Sheet 13A: the LS273 7L, cleared by
    CHACL, holds CHA13-8 for the alpha colour PROM and CHA14 for A12 of the *background* ROM 6N;
    CHA14 for A12 of the alpha ROM 7N comes from the LS273 5T, never cleared. So CHACL = 0
    clears the alpha colour and bit 8 of the background code; the alpha code keeps bit 8.
    `jtpole_tiles` follows the sheet and the MAME scene branch is patched ("fix(polepos): CHACL
    clears bit 8 of the background code"). Only Pole Position II (8 kB tile ROMs) can show it.
    Risk: the PP2 alpha ROM does not repeat the font in its upper half, so Z80 text written
    while CHACL = 0 would be garbled if bit 14 of the alpha words held junk. In MAME the only
    CHACL = 0 period is the boot RAM test (frames 0-250, until the Z80 sets CHACL), where the
    screen is RAM garbage anyway: scene polepos2/150 has 509 alpha and 546 view words with
    bit 14 set. The Z80 writes only the low byte of the video RAMs, so the game cannot keep
    bit 14 valid on its own; whether the board garbles boot text depends on the RAM contents
    at power on. Not checked further. Note also that, by the same reading of the sheet, 7L
    latches on 4H like the view code latch 6M, so whether CHACL clears the alpha colour (and
    not the background colour) is worth a second look.

## CPU and bus

12. **No bus timing.** No wait states, no arbitration, no slot structure.
13. **Z8002 cycle counts.** MAME's table is short for shifts, LDM, RET and the interrupt
    acknowledge (usage study). jtz8000 follows Zilog.
14. **NVI enable.** One variable for both CPUs (`pp.cpp:314-321`); the board has one flip-flop
    pair per CPU (sheets 5A, 5B).
15. **ADC, 06XX and MB88 timing** are approximations (`namco06.cpp:102-133`,
    `mb88xx.cpp:34-35`).
16. **READY bit 1.** MAME clears bit 1 of the READY port from line 128 on (`pp.cpp:291-296`).
    Sheet 8A: buffer 8F is a non-inverting LS367 and passes 128V, which is `vdump[7]`, so the
    bit is set from line 128 on. `jtpole_main` follows the sheet. The boot path does not read
    the bit (`bus.md`).

## Sound

17. **WSG mix.** Linear sum (`namco.cpp:618-660`) against the switched-resistor nodes with
    0.01 uF of sheet 7B (4.1). *Followed by the core* (`jtpole_snd_ana`): in each voice slot
    (16 pixels) the 4051 11F connects the source to the four nodes through the 4066 resistors
    (bit 3 = 4.7k ... bit 0 = 47k, 4066 11K pins 13/5/6/12); each node has 0.01 uF and 10k to
    the virtual ground of sheet 10A; the shared 4051 output loads the source (wave DAC
    220/470/1k/2.2k from the LS273 11E + R82 1k, CHANL 470 ohm). The wave DAC weights are not
    binary (10 : 4.7 : 2.2 : 1). Effects: a low-pass of a few kHz that moves with the gains
    (spectrum_wsg.csv) and level compression. Level: a wave voice and a CHANL voice share the
    same nodes, so the music is about as loud as the 54XX/52XX sounds and the engine
    (engine/WSG music RMS ratio +1.1 dB in the attract run without F54; MAME +12.1 dB). MAME's relative route gains (0.8, 0.9, 0.9 x 0.77) are not derived from the
    board. *Assumed* (data sheet typical values): CD4066B and CD4051B Ron 470 ohm at 5 V; LS273
    high level 3.5 V behind 90 ohm (about 2.9 V when it sources 7 mA into R81), low level
    behind 30 ohm. The levels depend on these values.
18. **CHANL routing.** Fixed level to all speakers (`pp.cpp:971-975`) against the per-voice
    gains through the 4051. *Followed by the core.* The game keeps voices 0 and 1 on CHANL2 /
    CHANL1 (0x23 = 0xF9 / 0xF8) or CHANL4 (0xFB) with all gains at 15. Consequences seen in the
    reference run: the 54XX thump when the MCUs leave reset (frame 242) is silent on the board
    because the voice gains are still 0, and speech is mixed at the music level.
    The 54XX outputs map as on sheet 9A: out2 (R4-R7, pins 17-20) = CHANL1, out1 (O4-O7) =
    CHANL2, out0 (O0-O3) = CHANL3, as MAME's discrete graph.
19. **Engine volume table.** `POLEPOS_R167_SHUNT` and `POLEPOS_R168_SHUNT` are computed from
    R166 (`pp_a:25-27`): a copy error, and MAME takes 250 ohm for the 4066. *Followed by the
    core*: Rf = R165 2.2k + R166 1k + R167 2.2k + R168 4.7k, each shorted by a 4066 (470 ohm)
    when XSON bit 3/4/5 is 0. Gains Rf/10k from 0.333 (slot 0, MAME 0.280) to 1.010 (slot 7,
    same). The R-2R ladder of sheet 9B ends with R220 27k on D0 at the D1 node and has no
    termination: the core uses the solved ladder currents (D0 weight 0.0063 instead of
    0.0039, D1 0.0086 instead of 0.0078 of full scale).
20. **Engine clock.** Uniform resampling at 24 kHz (`pp_a:18, 282-283`) against the uneven
    pulse train of two 7497. *Followed by the core* (`jtpole_eng`, `jt7497` x 2). Sheet 9B:
    11C (rate XSON) has ENABLE IN, STROBE and CLEAR grounded; its ENABLE OUT drives ENABLE IN
    and STROBE of 12B and its Z drives the UNITY/CASCADE input of 12B; 12B has B5-B1 =
    XSOUND[5:1], B0 grounded, Y = ADCLK. So the board gives N = 64 XSON + (XSOUND & 62) pulses
    per 4096 periods of 16H, while MAME uses N = 64 (XSON + 1) + (XSOUND & 62) + 1: the board
    engine is lower by 65/N_MAME (2.1 % at XSON = 48, 17 % at XSON = 5). Checked in the
    replay: RTL/MAME engine pitch equals the formula ratio within 0.18 % (85 stretches) and the
    ADCLK count equals a model of the two 7497 exactly (2398 frames, cumulative). The rate gates also make the ROM position advance unevenly, which adds
    sidebands (spectrum_eng7497_*.csv, before the filters).
21. **Speakers.** MAME guesses front/rear (`namco.cpp:408-413`). Sheet 2A: audio board A takes
    SOUND1+ and SOUND3+, board B SOUND2+ and SOUND4+; the speakers are only named LS1-LS4. The
    core folds left = SOUND1 + SOUND3, right = SOUND2 + SOUND4.
22. **52XX filter.** MAME replaces the CHANL4 network by a SPICE fit (100 Hz high-pass Q 0.3,
    1.2 kHz low-pass Q 0.8, gain 0.5; `pp_a:497-525`). The core models the fourth order network
    of sheet 9A (DAC with C35, R155 82k, C36, C38, R156, R157, C37); the two agree within 1 dB
    from 100 Hz to 2 kHz.
23. **Engine ROM halves.** Sheet 9B (5th and 8th printings): 12E (136014-111, CRC 8fdd2f6f,
    MAME offset 0x2000) has CE/OE on ECS = XSON5 inverted by 7N, i.e. it is enabled when
    XSON5 = 0; 12F (136014-110, MAME offset 0x0000) when XSON5 = 1. MAME plays the halves the
    other way round. The core inverts A13 of the engine bus (`jtpole_eng`). The odd slots hold
    the same data in both halves; slots 0, 2, 4 and 6 (XSON 48-55 is the race) change waveform.
24. **Output amplifiers.** MAME adds the sources linearly. On the board the four 12J summers
    (sheet 10A, -47k/10k and -47k/15k) clip at the LM324 swing; the core computes SOUND1-4 with
    that clipping before the stereo fold (attract run without F54: 0.17 % of the samples, 104 frames, mostly in the race with engine,
    music and tyre sounds together; output peak -0.7 dBFS, RMS -14.5 dBFS at audio gain 1.0).

Sound artifacts (before = MAME, after = core): `/nobackup/tasks/polepos/artifacts/trackD/`.

## Customs and inputs

25. **51XX TC is /VBLANK.** Sheet 8B wires 51XX pin 8 (/TC) to /VBLANK (sheet 7A: custom 07
    pin 18; LS368 5L makes VBLANK from it), so the timer input falls when the blanking starts.
    MAME agrees (`namco51.cpp:70-74` with `mb88xx.cpp:391-396`), but its time 0 is the start
    of VBLANK (line 240), which matters when MAME logs are replayed. `jtpole_cus` uses
    `tc_n = lvbl`.
26. **53XX reset.** Both printings of sheet 8B draw IOSEL on 53XX pin 5 (SO) and leave pin 3
    (/RESET) undrawn. MAME (`namco53.cpp` header) reads it as a misprint for /RESET, the only
    plausible reading, and `jtpole_cus` follows it: IOSEL resets all four MCUs.
27. **Start input.** MAME's IN0 bit 2 is an active-low `IPT_CUSTOM` that returns the inverse of
    SB0; the ioport code inverts active-low fields again, so the 51XX reads SB0 itself. Sheet 2A
    loops START 0 to START 1 on the harness, without an inverter. Same result.
28. **Steering.** MAME clocks one steering edge per 53XX read of R0 (`pp.cpp:362-390`). The
    FPGA sends 1 ms pulses from its own timer (`jtpole_steer.v`): with 500 us levels the 53XX
    lost edges while it served the Z80 reads.
29. **ADC0804 restart.** A write during a conversion restarts it (data sheet 2.7); MAME ignores
    it. The game never does it.

## ROM loading

30. **polepos2b cpu-4k.rom.** The bootleg replaces IC25 with a 4 kB ROM at 4000-5FFF of sub1.
    MAME loads it on D15-8 only. The MRA puts the byte on both halves of the 16-bit word
    (`cfg/mame2mra.toml`, region `sub1ext`), as IC25 drives its result on both bytes. MAME
    leaves the odd byte open. Harmless: polepos2b passes the boot test of `ver/bus`.

## Video output

31. **RGB output stage.** MAME's palette uses linear resistor weights (220/470/1k/2.2k). The
    board feeds them into a 2N3904 emitter follower with 1k from the base to GND (sheet 15B),
    which cuts off the darkest codes and lowers the mid levels. *Followed by the core*, from a
    SPICE model with a soft toe for codes 1-3 (`doc/video.md`). Scene simulations keep MAME's
    weights.

32. **Gear indicator.** Not on the board. MAME shows the shifter in its layout artwork
    (`polepos.lay`). The core writes HIGH or LOW in the game font at text row 28, columns 27-30,
    over the cells that hold the race-screen blank (0124), so it only appears in races and the
    attract race, where it shows the player's lever. DIP switch **Gear Indicator** (bit 22) turns
    it off. It is on by default on MiSTer, but the Pocket menu starts with it off because
    `mra/pocket.go` ignores the MRA default of on/off extra DIP switches. Scene simulations leave
    it off.
33. **Stick steering.** Not on the board. DIP switch **Steering** (bit 21) set to **Analog stick**
    makes sub1 take the car heading (825C) from the left stick instead of adding the change of the
    wheel count each frame. A sub1 ROM patch in `cfg/mame2mra.toml` (two `<patch>` entries per set
    in the MRA) jumps from the heading routine to code at 7F00, past the ROM data, that reads the
    word at 7FFE (`hdl/jtpole_stick.v`). With the switch on **Spinner** (bit 15 of that word set, as
    the FFFF of an empty socket) that code runs the replaced instructions and the game behaves as
    the original, 36 CPU clocks later per frame. The patch keeps
    the sub1 ROM checksum. In the qualifying lap the original heading slowly returns to the road
    curvature by itself, contacts with other cars nudge it and its gain depends on the heading; in
    stick mode the stick alone sets it (quadratic response up to +-127, about 91% of the stick is needed in the sharpest
    Pole Position II curves). Simulations keep the switch off unless `POLE_STICK` is defined.

## Tolerated differences

None. With the `pole-scene` MAME branch (patches for items 2, 3, 4, 6 and 11) the 29 track A
scenes (`$JOTEGO/scenes/pole/polepos` and `polepos2`: boot RAM test frames 50 and 150 with
CHACL = 0, attract frames 450-6000) match `jtsim -s` exactly, all layers enabled.

Not checked by the scenes: item 8 (raster effects; the core reads the road and scroll data per
line like the board), the custom 03 constant delay (item 5), the custom 07 sync positions
(placed in the middle of the blanking), background fine scroll value 2 (0, 1 and 3-7 occur),
real gameplay (attract mode only).
