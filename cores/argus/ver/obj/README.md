# Object list and image scan

Run `simunit.sh --run cores/argus/ver/obj` after sourcing `setprj.sh`. This bench requires no game data. For Z80 execution with the four object EPROMs, use `cores/argus/ver/boot/sim.sh --objects 4 720 dma`. The latter reads the configured Argus archive and checks its contents. Both tests model a working board, including the two +5 V branches found open on the sample.

## Schedule

Use a common clock with at least one inactive tick between pixel enables. The boot test supplies a 12 MHz master clock and a 6 MHz pixel enable. The timer wraps from H511 to H128 and from V511 to V220. Coordinates below refer to the current count just before a pixel edge.

| Event | Raster position or condition |
| --- | --- |
| Request CPU bus | V496 H128 |
| Copy through the work RAM | 96 records, five bytes each, every four master ticks after grant and RAM setup |
| Start IC71 reads | V500 H128 |
| Sample Y, X, flags, code, color | H129, 131, 133, 135, 137 for the first object |
| Advance the list | DC = F7 with OC = 7 during drawing |
| Draw | V500 H138 through V272 H137 across vertical reload |
| Read VL | H267 through H138 across horizontal reload, starting on V272 |
| Clear the pair | After both bytes have reached the output latches |

A record occupies 16 bytes at F200–F7FF. Offsets B–F go to slots 3–7 of eight at list records 20–7F in hex. Each transfer checks the original RAM address and the compacted address. The copy needs 960 pixel periods plus arbitration and setup. The first granted byte to the last spans 479 intervals. There are four lines available before V500. The active draw interval spans exactly 64 lines, or 96 × 16 × 16 positions. Fetching the next record overlaps the last eight positions. The delayed flags and color still apply to the previous pattern until its last pair has been consumed.

The X preload is nine bits including inverted attribute bit 0. Only X8 high and delayed attribute bit 1 high permit a dot. The low nibble F leaves the previous pixel intact. Later opaque writes replace earlier pixels at the same location. The two 32 KiB banks share a pair address. A rising X0 copies both bytes to the display latches. Flip changes the read row, pair and byte order. It never changes the draw addresses.

## Evidence and limits

The [timer](../timer/README.md), [list and ROM](../objrom/README.md), [address](../objaddr/README.md) and [bank control](../objpair/README.md) tests constrain the individual paths. The combined schedule is a prediction. Only the V496 clear variant is implemented for object and video runs. Other DMA phases are available in the CPU bench.

* IC58 pin 8 drives IC53 pin 11 and stops the byte counter at slot 7. The boot bench checks that the drawing sequencer has reached this slot at every F7 request. The unit test can also inhibit the step to repeat the first record throughout drawing.
* The simultaneous write with both transceivers disabled is modeled as FF from the pull-ups. This clears a pair after capture. The retained bus value and write margin need a hardware check.
* The asynchronous counter clear at V272 H136 leaves DC0 low twice. The model repeats the pen from column 14 at the last dot of the last object. In a reversed scan, the fall of row select at V496 H138 also removes the parity inversion at the last sample. The test puts distinct pixels at both boundaries. Neither boundary has been observed on hardware.

The boot oracle renders the raw Z80 memory at the first transfer into a separate image using coordinate arithmetic. It checks every VL byte after the first complete draw. The first scan only initializes the visible SRAM rows. The reported difference counts give the number of differing pixel positions and affected scans for the previous list and for live RAM at both ends of visible scanout. The held-step comparison counts pixels. These are tests of alternative timing models within the same CPU run. The [video test](../video/README.md) checks which differences survive the mixer.
