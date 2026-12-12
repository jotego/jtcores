# Toki PCB core

Toki and Juju Densetsu for MiSTer and Analogue Pocket. This implementation
follows the 18-sheet Toki schematic and PCB logic-analyzer captures. MAME is
used to cross-check behavior and identify ROM sets. Cabal still uses the
existing `jttoki` core; this core does not emulate Cabal or bootleg boards.

## Board-to-RTL map

| Schematic sheets | Main RTL |
| --- | --- |
| 1–4: CPU, memory, address decode and controls | [`main.v`](hdl/main.v), [`adrs.v`](hdl/adrs.v), `pld20.v`, `pld21.v` |
| 5–6: raster and memory DMA | [`sei0050bu.v`](hdl/sei0050bu.v), [`video.v`](hdl/video.v), `pld22.v`, [`mdma.v`](hdl/mdma.v) |
| 7–10: backgrounds, text, palette and priority | [`scrn_bk.v`](hdl/scrn_bk.v), [`sei0021bu.v`](hdl/sei0021bu.v), [`scrn4.v`](hdl/scrn4.v), [`clut.v`](hdl/clut.v) |
| 11–12: sound and sound CPU | [`music1.v`](hdl/music1.v), [`music2.v`](hdl/music2.v), [`hb41.v`](hdl/hb41.v), `sei0100bu.v`, `sei80bu.v`, `pld23.v` |
| 13–15: object position, DMA and secondary list | [`hvpos.v`](hdl/hvpos.v), [`objdma.v`](hdl/objdma.v), `pld24.v`, `pld25.v`, [VCHECK](hdl/sg0140_vcheck.v), [SORT48](hdl/sg0140_sort48.v), [`scnddma.v`](hdl/scnddma.v) |
| 16–18: object serializers, ROM addressing and line stores | [`objps.v`](hdl/objps.v), `pld29.v`, [`linecunt.v`](hdl/linecunt.v), [`sei0060bu.v`](hdl/sei0060bu.v), [`linebuf.v`](hdl/linebuf.v) |

The chip models describe the observed pin behavior; they are not die netlists.
For example, the sheet-16 U163/U169 outputs directly control serializer
direction, while the sheet-15 list RAM and sheet-18 FIND stores have explicit
FPGA storage. The exact SG0140/SIS6091B internals are not established. The
PLD29 caller and SEI0060 bank/clear logic use the validated FPGA phases instead
of claiming literal timing at every pin. The analogue HB-41 network is modeled
digitally; the original DAC and power amplifier are not reproduced.

Two boundaries are still open: VCHECK excludes zero-Y descriptors to avoid
admitting empty slots, and the SCR4 cache can suppress the first lookup if its
address is all ones immediately after reset. Neither has been observed as a
failure in the tested stock or MAD sequences.

## SG0140 package modes

Toki uses four physical packages of the same SG0140 type. On each package,
pins 37 and 36 are hard-wired for one role; all four packages operate in
parallel.

| Package | Sheet | Pin 37 | Pin 36 | Role and RTL |
| --- | ---: | --- | --- | --- |
| U101 | 10 | GND | GND | `00` — [ABSEL](hdl/sg0140_absel.v), color and opacity selection |
| U1412 | 14 | GND | VCC | `01` — [SORT48](hdl/sg0140_sort48.v), sprite-list addressing and limit |
| U1411 | 14 | VCC | GND | `10` — [VCHECK](hdl/sg0140_vcheck.v), vertical visibility and sprite-row selection |
| U173 | 17 | VCC | VCC | `11` — [OHMAX](hdl/sg0140_ohmax.v), sprite X and ROM-address latch logic |

The mode codes above read `{pin 37, pin 36}`. On U1411, the adjacent pin 35
receives `OBJEN/3` from PLD24; it is not a mode strap. Each package is one
[`sg0140`](hdl/sg0140.v) instance with a fixed `MODE` parameter. The wrapper
elaborates only the selected role; it adds no mux or clock stage. Its
mode-specific ports name functions, not physical pins shared between modes.
The four role modules do not model the internal netlist or live mode switching.

## FPGA substitutions

| Source | Why it is present |
| --- | --- |
| `fpga_async_set_clear.v` | Implements the held preset/clear state of MDMA U654A and OBJDMA U148 without a combinational feedback loop. |
| `toki_bk_sdram_adapter.v` | Meets the background row deadlines and revalidates the completed row after an effective scroll change. |
| `jtframe_rom_pair_cache.v` | Holds the packed SCR4 bytes together for the original T3F load phase. |
| `jtframe_rom_fetch4.v`, `jtframe_rom_cache4.v` | Fetches four sparse words over an acknowledged ROM port; the object cache stores and tags the completed row. |
| `toki_obj_sdram_adapter.v`, `obj_desc_pair_fifo.v`, `obj_dual_row_replay.v` | Queues descriptors and publishes complete object rows without stalling the raster. The cache's internal word selection does not drive serializer direction. |
| `obj_secondary_list_bridge.v` | Aligns U141 descriptor flags and the U151/U152/U153 write pulses around clocked FPGA RAM. |
| `sis6091B_atomic.v` | Provides registered Q/FIND and an atomic logical clear for the sheet-18 line stores. |

The main CPU uses JTFrame wait states for SDRAM instead of the board's grounded
`/DTACK`. The sound-program ROMs load into BRAM before the CPU starts. JTFrame
samples the palette output on enables derived from the core's existing P6M/N6M
phases; this is an output interface choice, not a change to the board raster.

## Build and verification

From a configured JTcores shell:

```sh
jtcore tokipcb -t mister --nodbg
jtcore tokipcb -t pocket --nodbg
simunit.sh --run cores/tokipcb/ver/objdma_u148
simunit.sh --run cores/tokipcb/ver/sort48_limit
simunit.sh --run cores/tokipcb/ver/sg0140_modes
```

Generate the MRAs with JTFrame. MiSTer uses the original ROM ZIPs with those
MRAs. On Pocket, regenerate the packed ROMs for `Assets/jttokipcb/common`:
the old `jttoki` packed ROM layout is not compatible. Cabal's `jttoki` assets
are unchanged. ROMs and bitstreams are not included in this source directory.
