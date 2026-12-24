# Combined video scan

Source `setprj.sh` at the repository root. The first command runs with synthetic patterns. The others need the configured Argus archive. The DIP and sound checks also require KiCad CLI.

```sh
simunit.sh --run cores/argus/ver/video
cores/argus/ver/boot/sim.sh --video 4 720 dma
cores/argus/ver/boot/sim.sh --video --map-flip 6 300 dma
cores/argus/ver/boot/sim.sh --sound --video --map-dip 4 720 dma
```

The boot bench connects the [CPU object raster](../obj/README.md) to the video board through VL. The Z80 accesses the layer memories and palettes through their CPU ports. The text, tile and map ROMs are external to the video block. Keep their data valid at the sampling edge. There must be at least one master cycle between pixel enables. The memories use JTFRAME dual ports. The original bus arbitration, high impedance intervals and access delays are separate hardware questions.

## Layer timing

* BG0 uses the [map pipeline](../map/README.md). BG1 adds scroll to the captured vertical coordinate and to the horizontal position, normalizing its three timing bits with the flip signal. Phases 5 and 7 capture RAM data, phase 7 loads the code and reversal controls and phase 1 latches the color. Odd phases load the next pattern pair.
* The [text pipeline](../text/README.md) uses H modulo eight. Its extra output register aligns it with the other layers. Text overrides BG1, which overrides BG0. Pen F passes the choice to the next layer. With BG1 disabled its pen bus floats. The model selects the map for a transparent character and marks that sample invalid.
* The priority and object registers sample H267–511 and H128–138. The DAC model registers the result one pixel later, for H268–511 and H128–139. The first line begins at V272 and the last finishes at V496. The exact analog blanking edges remain unverified.

## Palette and priority

C300–C303 select the BG0 registers with A7–5 and A2 ignored. C308–C30C select BG1 scroll and enable with A7–5 ignored. C4xx selects the object palette. C5xx–C7xx do not select it. C800–CBFF and CC00–CFFF supply two parts of the layer palette. The four unconnected low read bits of IC79 return ones in the model. CPU readback checks only driven bits.

The word at C400 + VL[6:0] and the high nibble at C480 + VL[6:0] supply the object magnitude. The low three bits of the second byte select subtraction in adder order. Bit 3 keeps the background operand when an opaque object is enabled. A transparent object still addresses a palette entry. This allows FF on VL to select the intensity entry. The [color arithmetic](../colmix/README.md) reflects a positive overflow around 15 and clips a negative result to zero.

Registered BANK1 at IC78 pin 11 blocks objects over text in the model. A direct continuity test confirmed the connection from IC64 pin 5 to IC78 pin 11. Both pins also have continuity to the same via under IC79. BANK0 and registered VL7 together block an object over an opaque BG1 pixel. The boot bench retains the live character opacity at IC66 pin 6 as a negative control. That pin measured open to IC78 pin 11.

The output keeps the schematic DAC bit order. The three adder paths in order are IC159, IC160 and IC161. In the current schematic their outputs reach edge pins 7, 6 and F respectively. The adapter assigns green, red and blue to those pins. The emulator would interpret the same three groups as blue, green and red. Check a known pattern through the physical adapter before assigning final RGB pins.

## Checks

The synthetic test covers both scan directions, all low scroll phases, row and column reversals, CPU readback, mirrors, palette changes between pixel clocks, overlapping layers and signed mixtures. The boot test compares the layer streams with independent coordinate lookups and the DAC with integer arithmetic. It includes the eleven pixels across the horizontal reload. The layer comparisons allow time for register changes and RAM writes to propagate. The counters for settling and undriven pixels describe separate checks.

The replay uses the display-time palette at each pixel and the layer and priority inputs from that scan. It replaces only the object list with the work RAM contents at the end of the scan. The reported DAC differences count changed valid pixels and scans, excluding the first uninitialized object scan. This measures the effect of removing the object snapshot. A comparison with a running board still needs aligned capture and stimulus.
