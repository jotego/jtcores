/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-9-2022 */

package mem

import (
	"fmt"
	"strings"

	"jotego/jtframe/macros"
)

func (cfg *MemConfig) check_gfx_sort() error {
	for _, bank := range cfg.SDRAM.Banks {
		for _, each := range bank.Buses {
			switch each.Gfx {
			case "", "hvvv", "hvvvx", "hvvvxx",
				"hvvvv", "hvvvvx", "hvvvvxx",
				"hhvvv", "hhvvvv", "hhvvvx", "hhvvvvx", "hhvvvxx", "hhvvvvxx",
				"vhhvvv", "vhhvvvx", "vhhvvvxx":
			default:
				return fmt.Errorf("Unsupported gfx_sort %s", each.Gfx)
			}
		}
	}
	return nil
}

const no_gfx_range = "0;"

func (cfg *MemConfig) fill_gfx_sort() (e error) {
	// this will not merge correctly hhvvv and hhvvvx used together, that's
	// not supported in jtframe_dwnld at the moment
	var b0 [5]int
	all := []*string{&cfg.Gfx4, &cfg.Gfx8, &cfg.Gfx16, &cfg.Gfx16b, &cfg.Gfx16c}
	for k, match := range []string{"hvvv", "hhvvv", "hhvvvv", "vhhvvv", "hvvvv"} {
		if *all[k], b0[k], e = cfg.make_gfx(match); e != nil {
			return e
		}
	}
	if cfg.Gfx8b0, e = solve_bit0("gfx4/8", cfg.Gfx4, cfg.Gfx8, b0[0], b0[1]); e != nil {
		return e
	}
	cfg.Gfx16b0, e = solve_bit0_3("gfx16/16b/16c", cfg.Gfx16, cfg.Gfx16b, cfg.Gfx16c, b0[2], b0[3], b0[4])
	return e
}

func (cfg *MemConfig) make_gfx(match string) (string, int, error) {
	ranges, b0, e := cfg.make_gfx_ranges(match)
	if e != nil || len(ranges) == 0 {
		return no_gfx_range, 0, e
	}
	verilog_expr := cfg.join_ranges(ranges)
	return verilog_expr, b0, nil
}

func (cfg *MemConfig) make_gfx_ranges(match string) (ranges []string, b0 int, e error) {
	ranges = make([]string, 0)
	for k, bank := range cfg.SDRAM.Banks {
		bank_start := make([]string, 0)
		appendif(&bank_start, "JTFRAME_HEADER")
		appendif(&bank_start, fmt.Sprintf("JTFRAME_BA%d_START", k))
		for j, each := range bank.Buses {
			if each.Gfx != match && each.Gfx != (match+"x") && each.Gfx != (match+"xx") {
				continue
			}
			start_offset := make([]string, len(bank_start))
			copy(start_offset, bank_start)
			if each.Offset != "" {
				start_offset = append(start_offset, fmt.Sprintf("(%s<<1)", each.Offset))
			}
			// bit 0 should be the one containing the first H bit
			if strings.HasSuffix(each.Gfx, "x") {
				b0 = 1
			}
			if strings.HasSuffix(each.Gfx, "xx") {
				b0 = 2
			}
			new_range := ""
			if len(start_offset) > 0 {
				addr0 := fmt.Sprintf("(%s)", strings.Join(start_offset, "+"))
				new_range = fmt.Sprintf("ioctl_addr>=(%s)", addr0)
			}
			addr1 := ""
			end_offset, e := cfg.find_gfx_sort_end(k, j, bank.Buses, bank_start)
			if e != nil {
				return nil, 0, e
			}
			if len(end_offset) > 0 {
				addr1 = strings.Join(end_offset, "+")
				new_range = fmt.Sprintf("%s && ioctl_addr<(%s)", new_range, addr1)
			}
			new_range = fmt.Sprintf("(%s) /* %s */", new_range, each.Name)
			if each.Gfx_en != "" {
				new_range = fmt.Sprintf("(%s & %s)", new_range, each.Gfx_en)
			}
			ranges = append(ranges, new_range)
		}
	}
	return ranges, b0, nil
}

func solve_bit0(msg, a, b string, a0, b0 int) (int, error) {
	if a != no_gfx_range && b == no_gfx_range {
		return a0, nil
	}
	if a == no_gfx_range && b != no_gfx_range {
		return b0, nil
	}
	if a == no_gfx_range && b == no_gfx_range {
		return 0, nil
	}
	return 0, fmt.Errorf("%s have different bit 0 settings. They need to share the same bit 0\nGot\t%s\n\t%s", msg, a, b)
}

func solve_bit0_3(msg, a, b, c string, a0, b0, c0 int) (int, error) {
	first, e := solve_bit0(msg, a, b, a0, b0)
	if e != nil || c == no_gfx_range {
		return first, e
	}
	if a == no_gfx_range && b == no_gfx_range {
		return c0, nil
	}
	if first != c0 {
		return 0, fmt.Errorf("%s have different bit 0 settings. They need to share the same bit 0\nGot\t%s\n\t%s\n\t%s", msg, a, b, c)
	}
	return first, nil
}

func appendif(ss *[]string, mac string) {
	if macros.IsSet(mac) {
		*ss = append(*ss, "`"+mac)
	}
}

// bank_start is the download address of the bank: bus offsets are relative to it
func (cfg *MemConfig) find_gfx_sort_end(bank, bus int, Buses []SDRAMBus, bank_start []string) ([]string, error) {
	if bus+1 == len(Buses) || Buses[bus].Gfx_en != "" {
		return cfg.set_gfx_sort_end_at_next_bank(bank), nil
	} else {
		return cfg.set_gfx_sort_end_at_next_bus(bank, bus, Buses, bank_start)
	}
}

func (cfg *MemConfig) set_gfx_sort_end_at_next_bank(bank int) (end_offset []string) {
	end_offset = make([]string, 0)
	if macros.IsSet(fmt.Sprintf("JTFRAME_BA%d_START", bank+1)) { // is there another bank
		appendif(&end_offset, "JTFRAME_HEADER")
		end_offset = append(end_offset, fmt.Sprintf("`JTFRAME_BA%d_START", bank+1))
	} else if macros.IsSet("JTFRAME_PROM_START") {
		appendif(&end_offset, "JTFRAME_HEADER")
		end_offset = append(end_offset, "JTFRAME_PROM_START")
	}
	return end_offset
}

func (cfg *MemConfig) set_gfx_sort_end_at_next_bus(bank, bus int, Buses []SDRAMBus, bank_start []string) (end_offset []string, e error) {
	end_offset = make([]string, 0)
	if Buses[bus+1].Offset == "" {
		return nil, fmt.Errorf("Error: missing offset of bus entry %s (bank %d)\nYou need to define it as the previous entry has gfx_sort definition", Buses[bus+1].Name, bank)
	}
	// the next bus starts at its offset from the bank start, not from this bus
	end_offset = append(end_offset, bank_start...)
	end_offset = append(end_offset, fmt.Sprintf("(%s<<1)", Buses[bus+1].Offset))
	return end_offset, nil
}

func (cfg *MemConfig) join_ranges(ranges []string) (verilog string) {
	verilog = strings.Join(ranges, "||\n    ")
	verilog += ";"
	return verilog
}
