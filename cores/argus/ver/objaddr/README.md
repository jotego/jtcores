# Object image SRAM addressing

Run `cores/argus/ver/objaddr/gates.sh` to export the unified KiCad schematic and compare its address gates with `jtargus_objaddr`. Pass an existing unified KiCad XML file to use that netlist. The ROM-free simunit checks the RTL without KiCad. After sourcing `setprj.sh`, run `simunit.sh --run cores/argus/ver/objaddr`.

Supply `x` from the low eight horizontal position counter bits, `draw_y` from IC90 and IC91, and `read_y` as the already captured vertical position in VJ0 through VJ7 order. With `row_sel` low the address uses the draw counters. With `row_sel` high IC103 and IC104 select the captured video row after the IC101 and IC102 vertical XORs. Supply `flip` from CPU IC26.2. IC52.8 produces the horizontal inversion `fx` only when both `flip` and `row_sel` are high. This output also feeds `jtargus_objpair`. IC3.4 is tied high, so IC3.6 passes `flip` to the vertical XORs. The draw row bypasses those gates. Horizontal inversion changes the seven address bits from X1 through X7 and the separate `pixel_half` bit from IC41.3. That parity matches the input to IC85.1 and to the parity logic in `jtargus_objpair`.

Both 32 KiB byte banks see the same 13-bit address and active-low `cs_n` lines. Address bits 12–7 carry the low six bits of the selected row. Bits 6–0 carry the horizontal pair address. IC108 selects a chip in each bank using the high two bits of the selected row.

| Select | Bank A | Bank B |
| --- | --- | --- |
| `cs_n[0]` | IC5 | IC31 |
| `cs_n[1]` | IC6 | IC42 |
| `cs_n[2]` | IC15 | IC43 |
| `cs_n[3]` | IC30 | IC55 |

The bench covers all 65,536 positions in each of the four control combinations with distinct draw and read rows. It also sweeps the inactive row input while holding the selected row fixed. The gate check reads the address and chip select at every SRAM and checks pixel parity separately. Scratch netlist mutations that swap the row sources on IC104, swap two bank B chip selects, or bypass the pixel parity XOR must fail.

IC88 pin 15 selects both IC103 and IC104 and gates horizontal reversal through IC52. The address test drives this pin. The [timer gate test](../timer/README.md) checks its timing under both possible sampling orders. Counter loads, the use of IC39 for higher X bits, IC110 capture timing, SRAM output and write enables, and display timing remain outside its scope. The gate model reflects the current schematic, including provisional wires.
