// SPDX-License-Identifier: GPL-3.0-or-later

package mem

import (
	"fmt"
	"io"

	"jotego/jtframe/macros"
)

// All clients of a writable location must use chip 0, including read-only
// aliases (e.g. Out Run's map1/map2). Decode the final bank-local word
// address after arbitration. Offsets count words, addr_width counts bytes.
func (cfg *MemConfig) writeGamebubRAMMap(w io.Writer) {
	fmt.Fprintln(w, "\nmodule jtframe_gamebub_ram_map #(parameter BANK=0)(input [21:0] addr, output ram);")
	fmt.Fprint(w, "assign ram = 1'b0")
	symbols := ParamSymbols(cfg.Params)
	for bank, b := range cfg.SDRAM.Banks {
		for _, bus := range b.Buses {
			if !bus.Rw {
				continue
			}
			var start int64
			var err error
			if bus.Offset != "" {
				start, err = macros.EvalWith(bus.Offset, symbols)
			}
			// Match slot_addr_width. The 8-bit RAM port passes the full
			// address to jtframe_ram_rq, including the byte select.
			bits := bus.Addr_width - 1
			if bus.Data_width == 8 {
				bits++
			}
			// On an unknown or wrapping range, keep the entire bank on chip 0.
			const limit = 1 << 22
			if err != nil || bits < 0 || bits >= 22 || start < 0 || start > limit-(1<<bits) {
				fmt.Fprintf(w, "\n    || BANK==%d", bank)
				break
			}
			last := start + (1 << bits) - 1
			// Include whole four-word bursts even for unaligned boundaries.
			fmt.Fprintf(w, "\n    || (BANK==%d && addr[21:2]>=20'h%05x && addr[21:2]<=20'h%05x)", bank, start>>2, last>>2)
		}
	}
	fmt.Fprintln(w, ";\nendmodule")
}
