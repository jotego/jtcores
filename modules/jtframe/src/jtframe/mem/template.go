/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-9-2022 */

package mem

import (
	"fmt"
	"text/template"
)

// Template helper functions: implementation of "Bus" interface (see types.go)
func (bus SDRAMBus) Get_aw() int       { return bus.Addr_width }
func (bus BRAMBus) Get_aw() int        { return bus.Addr_width }
func (bus AudioCh) Get_aw() int        { return bus.Data_width }
func (bus SDRAMBus) Get_dw() int       { return bus.Data_width }
func (bus BRAMBus) Get_dw() int        { return bus.Data_width }
func (bus AudioCh) Get_dw() int        { return bus.Data_width }
func (bus SDRAMCacheLine) Get_dw() int { return bus.Data_width }
func (bus SDRAMCacheLine) Get_aw() int { return cache_line_aw(bus) }
func (bus SDRAMBus) Get_dname() string { return bus.Name + "_data" }
func (bus BRAMBus) Get_dname() string {
	if bus.ROM.Offset != "" {
		return bus.Name + "_data"
	} else {
		return bus.Name + "_dout"
	}
}
func (bus AudioCh) Get_dname() string          { return bus.Name }
func (bus SDRAMCacheLine) Get_dname() string   { return bus.Name }
func (bus SDRAMBus) Is_wr() bool               { return bus.Rw }
func (bus AudioCh) Is_wr() bool                { return false }
func (bus BRAMBus) Is_wr() bool                { return bus.Rw || bus.Dual_port.Rw }
func (bus SDRAMCacheLine) Is_wr() bool         { return bus.Rw }
func (bus SDRAMBus) Is_nbits(n int) bool       { return bus.Data_width == n }
func (bus BRAMBus) Is_nbits(n int) bool        { return bus.Data_width == n }
func (bus AudioCh) Is_nbits(n int) bool        { return bus.Data_width == n }
func (bus SDRAMCacheLine) Is_nbits(n int) bool { return bus.Data_width == n }

func addr_range(bus Bus) string {
	return fmt.Sprintf("[%2d:%d]", bus.Get_aw()-1, cache_data_aw0(bus.Get_dw()))
}

func data_range(bus Bus) string {
	return fmt.Sprintf("[%2d:0]", bus.Get_dw()-1)
}

func data_name(bus Bus) string     { return bus.Get_dname() }
func writeable(bus Bus) bool       { return bus.Is_wr() }
func is_nbits(bus Bus, n int) bool { return bus.Is_nbits(n) }
func byte_en_width(dw int) int     { return dw >> 3 }
func bram_latch_input(latch string) int {
	switch latch {
	case "inputs", "all":
		return 1
	default:
		return 0
	}
}
func bram_latch_output(latch string) int {
	switch latch {
	case "outputs", "all":
		return 1
	default:
		return 0
	}
}
func valid_bram_latch(latch string) bool {
	switch latch {
	case "", "none", "inputs", "outputs", "all":
		return true
	default:
		return false
	}
}
func cache_inval_mask(lines []SDRAMCacheLine, source int) string {
	mask := 0
	if source < len(lines) {
		targets := make(map[string]bool, len(lines[source].Flush.Invalidates))
		for _, each := range lines[source].Flush.Invalidates {
			targets[each] = true
		}
		for k, each := range lines {
			if targets[each.Name] {
				mask |= 1 << k
			}
		}
	}
	return fmt.Sprintf("8'b%08b", mask)
}

var funcMap = template.FuncMap{
	"addr_range":            addr_range,
	"cache_line_aw":         cache_line_aw,
	"cache_line_addr_range": cache_line_addr_range,
	"cache_inval_mask":      cache_inval_mask,
	"data_range":            data_range,
	"slot_addr_width":       slot_addr_width,
	"data_name":             data_name,
	"writeable":             writeable,
	"is_nbits":              is_nbits,
	"byte_en_width":         byte_en_width,
	"bram_latch_input":      bram_latch_input,
	"bram_latch_output":     bram_latch_output,
}
