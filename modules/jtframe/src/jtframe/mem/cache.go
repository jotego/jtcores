/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-9-2022 */

package mem

import (
	"fmt"
	"math/bits"
	"strconv"
	"strings"

	"jotego/jtframe/macros"
)

func cache_line_span_bytes(line SDRAMCacheLine) int {
	if line.Span_bytes != 0 {
		return line.Span_bytes
	}
	return line.At.Length_bytes
}

func cache_line_aw(line SDRAMCacheLine) int {
	span_bytes := cache_line_span_bytes(line)
	if span_bytes == 0 {
		return 0
	}
	return bits.Len(uint(span_bytes)) - 1
}

func cache_data_aw0(dw int) int {
	switch dw {
	case 8:
		return 0
	case 16:
		return 1
	case 32:
		return 2
	case 64:
		return 3
	case 128:
		return 4
	default:
		return 0
	}
}

func cache_line_addr_range(line SDRAMCacheLine) string {
	aw0 := cache_data_aw0(line.Data_width)
	return fmt.Sprintf("[%2d:%d]", cache_line_aw(line)-1, aw0)
}

func cache_line_uses_banked_at(line SDRAMCacheLine) bool {
	return line.At.Defined || line.At.Length != "" || line.At.Offset != "" || line.At.Bank != 0 || line.At.Chip != 0
}

func cache_bank_size_bytes() int64 {
	if macros.IsSet("JTFRAME_SDRAM_LARGE") || macros.IsSet("JTFRAME_SDRAM_XL") {
		return 16 * 1024 * 1024
	}
	return 8 * 1024 * 1024
}

func cache_total_sdram_bytes() int {
	if macros.IsSet("JTFRAME_SDRAM_XL") {
		return int(cache_bank_size_bytes() << 3)
	}
	return int(cache_bank_size_bytes() << 2)
}

func (cfg *MemConfig) check_cache_lanes() error {
	if len(cfg.SDRAM.Cache_lanes) == 0 || len(cfg.SDRAM.Cache_lanes) > 8 {
		return fmt.Errorf("jtframe mem: the number of cache-lanes must be between 1 and 8 but %d were found", len(cfg.SDRAM.Cache_lanes))
	}
	symbols := ParamSymbols(cfg.Params)
	total_cache, max_cache_size, err := cfg.parse_cache_lanes(symbols)
	if err != nil {
		return err
	}
	if err := cfg.check_cache_invalidation(symbols); err != nil {
		return err
	}
	if total_cache > 512*1024 {
		return fmt.Errorf("jtframe mem: cache-lanes use %d bytes of BRAM, which must stay below 512kB", total_cache)
	}
	burst_len := max_cache_size
	if cfg.SDRAM.Burst != "" {
		var err error
		burst_len, err = ParseSize(cfg.SDRAM.Burst)
		if err != nil {
			return fmt.Errorf("jtframe mem: invalid sdram.burst: %w", err)
		}
	} else {
		cfg.SDRAM.Burst = format_memory_size(max_cache_size)
	}
	if burst_len&(burst_len-1) != 0 {
		return fmt.Errorf("jtframe mem: burst size %d bytes is not an exact power of two", burst_len)
	}
	burst_limit := 512
	if macros.IsSet("JTFRAME_SDRAM_LARGE") || macros.IsSet("JTFRAME_SDRAM_XL") {
		burst_limit = 1024
	}
	if burst_len > burst_limit {
		return fmt.Errorf("jtframe mem: burst size %d bytes exceeds the %d-byte limit", burst_len, burst_limit)
	}
	if cfg.verbose {
		cfg.report_cache_lanes(total_cache)
	}
	return nil
}

func (cfg *MemConfig) parse_cache_lanes(symbols map[string]string) (total_cache, max_cache_size int, err error) {
	bank_size_bytes := cache_bank_size_bytes()
	total_sdram_bytes := cache_total_sdram_bytes()
	for k := range cfg.SDRAM.Cache_lanes {
		line := &cfg.SDRAM.Cache_lanes[k]
		line.Full_range = false
		line.Span_bytes = 0
		if line.Rw && k >= 4 {
			return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s enables rw, but only the first four cache-lanes may use rw", line.Name)
		}
		if line.Flush.Enable && !line.Rw {
			return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s enables flush, but flush requires rw", line.Name)
		}
		if line.Blocks.Count == 0 {
			return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s must define blocks.count and it cannot be zero", line.Name)
		}
		switch line.Data_width {
		case 8, 16, 32, 64, 128:
		default:
			return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s uses unsupported data_width %d", line.Name, line.Data_width)
		}
		if _, e := ResolveSimfileDataWidth("cache-lane", line.Name, line.Data_width, line.Simfile.Big_endian); e != nil {
			return 0, 0, fmt.Errorf("jtframe mem: %w", e)
		}
		if cfg.verbose && cfg.SDRAM.Big_endian && line.Data_width != 32 {
			fmt.Printf("WARNING: sdram.big_endian only applies to 32-bit cache-lanes; %s uses %d bits and will force little-endian packing\n",
				line.Name, line.Data_width)
		}
		size_bytes, e := ParseSize(line.Blocks.Size)
		if e != nil {
			return 0, 0, fmt.Errorf("jtframe mem: invalid cache size for %s: %w", line.Name, e)
		}
		if size_bytes&(size_bytes-1) != 0 {
			return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s uses a cache size of %d bytes, which is not an exact power of two", line.Name, size_bytes)
		}
		if size_bytes < 16 {
			return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s uses a cache size of %d bytes, which must be at least 16", line.Name, size_bytes)
		}
		line.Blocks.Size_bytes = size_bytes
		if size_bytes > max_cache_size {
			max_cache_size = size_bytes
		}
		if cache_line_uses_banked_at(*line) {
			if line.At.Bank < 0 || line.At.Bank > 3 {
				return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s targets invalid SDRAM bank %d", line.Name, line.At.Bank)
			}
			if line.At.Chip != 0 && !macros.IsSet("JTFRAME_SDRAM_XL") {
				return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s uses at.chip, but JTFRAME_SDRAM_XL is not set", line.Name)
			}
			if line.At.Chip < 0 || line.At.Chip > 1 {
				return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s targets invalid SDRAM chip %d", line.Name, line.At.Chip)
			}
			length_bytes, e := ParseSize(line.At.Length)
			if e != nil {
				return 0, 0, fmt.Errorf("jtframe mem: invalid length for %s: %w", line.Name, e)
			}
			line.At.Length_bytes = length_bytes
			line.Span_bytes = length_bytes
			if _, is_param := symbols[line.At.Offset]; line.At.Offset != "" && !is_param {
				if !strings.HasPrefix(line.At.Offset, "0x") && !strings.HasPrefix(line.At.Offset, "0X") {
					return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s offset must match a parameter name or an explicit hexadecimal value", line.Name)
				}
				if _, e := strconv.ParseUint(line.At.Offset[2:], 16, 64); e != nil {
					return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s offset must match a parameter name or an explicit hexadecimal value", line.Name)
				}
			}
			offset_words, e := resolve_cache_lane_offset_words(line.At.Offset, symbols)
			if e != nil {
				return 0, 0, fmt.Errorf("jtframe mem: invalid offset for cache-lane %s: %w", line.Name, e)
			}
			offset_bytes := offset_words << 1
			if offset_bytes+int64(length_bytes) > bank_size_bytes {
				return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s exceeds bank %d size (%d bytes offset + %d bytes length > %d bytes)", line.Name, line.At.Bank, offset_bytes, length_bytes, bank_size_bytes)
			}
		} else {
			line.At.Length_bytes = 0
			line.Full_range = true
			line.Span_bytes = total_sdram_bytes
		}
		line.Total = line.Blocks.Count * size_bytes
		total_cache += line.Total
	}
	return total_cache, max_cache_size, nil
}

func (cfg *MemConfig) check_cache_invalidation(symbols map[string]string) error {
	name_idx := make(map[string]int, len(cfg.SDRAM.Cache_lanes))
	for k, line := range cfg.SDRAM.Cache_lanes {
		name_idx[line.Name] = k
	}
	for src_idx, source := range cfg.SDRAM.Cache_lanes {
		if len(source.Flush.Invalidates) == 0 {
			continue
		}
		if !source.Flush.Enable {
			return fmt.Errorf("jtframe mem: cache-lane %s uses flush.invalidates, but flush.enable must be true", source.Name)
		}
		src_start, src_end, err := cache_lane_abs_range(source, symbols)
		if err != nil {
			return fmt.Errorf("jtframe mem: cache-lane %s flush.invalidates: %w", source.Name, err)
		}
		for _, target_name := range source.Flush.Invalidates {
			target_idx, found := name_idx[target_name]
			if !found {
				return fmt.Errorf("jtframe mem: cache-lane %s invalidates unknown cache-lane %s", source.Name, target_name)
			}
			if target_idx == src_idx {
				return fmt.Errorf("jtframe mem: cache-lane %s cannot invalidate itself", source.Name)
			}
			target := cfg.SDRAM.Cache_lanes[target_idx]
			if target.Rw {
				return fmt.Errorf("jtframe mem: cache-lane %s invalidates %s, but invalidation targets must be read-only", source.Name, target.Name)
			}
			tgt_start, tgt_end, err := cache_lane_abs_range(target, symbols)
			if err != nil {
				return fmt.Errorf("jtframe mem: cache-lane %s invalidate target %s: %w", source.Name, target.Name, err)
			}
			if src_end <= tgt_start || tgt_end <= src_start {
				return fmt.Errorf("jtframe mem: cache-lane %s invalidates %s, but their SDRAM ranges do not overlap", source.Name, target.Name)
			}
		}
	}
	return nil
}

func cache_lane_abs_range(line SDRAMCacheLine, symbols map[string]string) (start, end int64, err error) {
	if line.Full_range {
		return 0, int64(cache_total_sdram_bytes()), nil
	}
	offset_words, err := resolve_cache_lane_offset_words(line.At.Offset, symbols)
	if err != nil {
		return 0, 0, err
	}
	start = int64(line.At.Chip)*cache_bank_size_bytes()*4 + int64(line.At.Bank)*cache_bank_size_bytes() + (offset_words << 1)
	end = start + int64(line.At.Length_bytes)
	return start, end, nil
}

func resolve_cache_lane_offset_words(offset string, symbols map[string]string) (int64, error) {
	if offset == "" {
		return 0, nil
	}
	return macros.EvalWith(offset, symbols)
}

func (cfg *MemConfig) report_cache_lanes(total_cache int) {
	fmt.Println("SDRAM cache lanes:")
	fmt.Printf("%-12s %8s %8s %10s\n", "name", "blocks", "size", "total")
	for _, line := range cfg.SDRAM.Cache_lanes {
		fmt.Printf("%-12s %8d %8s %10s\n",
			line.Name,
			line.Blocks.Count,
			format_memory_size(line.Blocks.Size_bytes),
			format_memory_size(line.Total))
	}
	fmt.Printf("%-12s %8s %8s %10s\n", "TOTAL", "", "", format_memory_size(total_cache))
}

func format_memory_size(size_bytes int) string {
	if size_bytes%(1024*1024) == 0 {
		return fmt.Sprintf("%dMB", size_bytes/(1024*1024))
	}
	if size_bytes%1024 == 0 {
		return fmt.Sprintf("%dkB", size_bytes/1024)
	}
	return fmt.Sprintf("%dB", size_bytes)
}
