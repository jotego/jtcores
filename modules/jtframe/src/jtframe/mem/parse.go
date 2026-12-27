/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-9-2022 */

package mem

import (
	"errors"
	"fmt"
	"log"
	"math/bits"
	"os"

	"jotego/jtframe/common"
)

// ParseFile reads the file and the ones it includes, then filters and
// normalizes the result once
func ParseFile(core, filename string, cfg *MemConfig) error {
	if err := read_with_includes(core, filename, cfg); err != nil {
		return err
	}
	delete_optional(cfg)
	cfg.normalize_sdram_banks()
	cfg.normalize_bram_data_width()
	if err := cfg.normalize_bram(); err != nil {
		return err
	}
	if err := cfg.check_gfx_sort(); err != nil {
		return err
	}
	return nil
}

func (cfg *MemConfig) normalize_sdram_banks() {
	for k, bank := range cfg.SDRAM.Banks {
		ram_cnt := 0
		for j, each := range bank.Buses {
			if each.Rw {
				ram_cnt++
			}
			if each.Data_width == 0 {
				cfg.SDRAM.Banks[k].Buses[j].Data_width = 8
			}
		}
		if ram_cnt > 0 {
			cfg.SDRAM.Banks[k].MemType = fmt.Sprintf("ram%d", ram_cnt)
		} else {
			cfg.SDRAM.Banks[k].MemType = "rom"
		}
	}
}

func (cfg *MemConfig) normalize_bram_data_width() {
	for k, each := range cfg.BRAM {
		if each.Data_width == 0 {
			cfg.BRAM[k].Data_width = 8
		}
	}
}

func (cfg *MemConfig) normalize_bram() error {
	for k := range cfg.BRAM {
		bram := &cfg.BRAM[k]
		if !valid_bram_latch(bram.Latch) {
			return fmt.Errorf("BRAM %s has unsupported latch value %q", bram.Name, bram.Latch)
		}
		if !valid_bram_latch(bram.Dual_port.Latch) {
			return fmt.Errorf("BRAM %s dual port %s has unsupported latch value %q", bram.Name, bram.Dual_port.Name, bram.Dual_port.Latch)
		}
		if bram.Simfile.Big_endian && bram.Data_width == 8 {
			return fmt.Errorf("BRAM %s cannot use simfile.big_endian with 8-bit data width", bram.Name)
		}
		if bram.Size == nil {
			continue
		}
		if bram.Addr_width != 0 {
			return fmt.Errorf("BRAM %s cannot define both size and addr_width", bram.Name)
		}

		size_bytes, err := ParseSize(fmt.Sprint(bram.Size))
		if err != nil {
			return fmt.Errorf("invalid size for BRAM %s: %w", bram.Name, err)
		}
		if size_bytes > 512*1024 {
			return fmt.Errorf("invalid size for BRAM %s: size %d bytes exceeds 512kB", bram.Name, size_bytes)
		}
		if size_bytes&(size_bytes-1) != 0 {
			return fmt.Errorf("invalid size for BRAM %s: size %d bytes is not an exact power of two", bram.Name, size_bytes)
		}
		bram.Addr_width = bits.Len(uint(size_bytes)) - 1
	}
	return nil
}

func read_with_includes(core, filename string, cfg *MemConfig) error {
	if err := read_yaml(core, filename, cfg); err != nil {
		return err
	}
	if err := parse_include_files(core, cfg); err != nil {
		return err
	}
	// Reload the YAML to overwrite values that the included files may have set
	return read_yaml(core, filename, cfg)
}

// included files must exist and parse well. Only the top file may be missing
func parse_include_files(core string, cfg *MemConfig) error {
	include_copy := make([]Include, len(cfg.Include))
	copy(include_copy, cfg.Include)
	for _, entry := range include_copy {
		var ok bool
		entry.Core, entry.File, ok = common.IncludedFile(core, entry.Core, entry.File)
		if !ok {
			continue
		}
		fname := common.ConfigFilePath(entry.Core, entry.File)
		if !common.FileExists(fname) {
			return fmt.Errorf("jtframe mem: %s includes %s, which does not exist", core, fname)
		}
		// a file without an include list must not inherit the previous one
		cfg.Include = nil
		if e := read_with_includes(entry.Core, entry.File, cfg); e != nil {
			return fmt.Errorf("%w\n\twhile parsing the file included by %s", e, core)
		}
	}
	return nil
}

func unmarshal(buffer []byte, storage any) error {
	return common.UnmarshalYAML(buffer, storage)
}

func read_yaml(core, filename string, cfg *MemConfig) (e error) {
	filename = common.ConfigFilePath(core, filename)
	buf, e := os.ReadFile(filename)
	if e != nil {
		if errors.Is(e, os.ErrNotExist) {
			log.Println(e)
			return nil
		}
		return e
	}
	if cfg.verbose {
		fmt.Println("Read ", filename)
	}
	e = unmarshal(buf, cfg)
	if e != nil {
		return fmt.Errorf("jtframe mem: cannot parse file\n\t%s\n\t%w", filename, e)
	}
	if cfg.verbose {
		fmt.Println("jtframe mem: memory configuration:")
		fmt.Println(*cfg)
		fmt.Println()
	}
	return nil
}

func delete_optional(cfg *MemConfig) {
	delete_optional_bram(cfg)
	delete_optional_sdram(cfg)
	delete_optional_ioctl(cfg.BRAM, cfg.verbose)
}

func delete_optional_sdram(cfg *MemConfig) {
	for k, _ := range cfg.SDRAM.Banks {
		total := len(cfg.SDRAM.Banks[k].Buses)
		if total == 0 {
			continue
		}
		optional := make([]Optional, total)
		for j, _ := range cfg.SDRAM.Banks[k].Buses {
			optional[j] = &cfg.SDRAM.Banks[k].Buses[j]
		}
		enabled := find_enabled(optional)
		cfg.SDRAM.Banks[k].Buses = copy_enabled(cfg.SDRAM.Banks[k].Buses, enabled)
	}
	total := len(cfg.SDRAM.Cache_lanes)
	if total == 0 {
		return
	}
	optional := make([]Optional, total)
	for k := range cfg.SDRAM.Cache_lanes {
		optional[k] = &cfg.SDRAM.Cache_lanes[k]
	}
	enabled := find_enabled(optional)
	cfg.SDRAM.Cache_lanes = copy_enabled(cfg.SDRAM.Cache_lanes, enabled)
}

func delete_optional_bram(cfg *MemConfig) {
	total := len(cfg.BRAM)
	if total == 0 {
		return
	}
	optional := make([]Optional, total)
	for k, _ := range cfg.BRAM {
		optional[k] = &cfg.BRAM[k]
	}
	enabled := find_enabled(optional)
	cfg.BRAM = copy_enabled(cfg.BRAM, enabled)
}

func delete_optional_ioctl(all_bram []BRAMBus, verbose bool) {
	for k, _ := range all_bram {
		if !all_bram[k].Ioctl.Enabled() {
			if verbose {
				fmt.Printf("Delete IOCTL data for BRAM bus %s\n", all_bram[k].Name)
			}
			all_bram[k].Ioctl = BRAMBus_Ioctl{}
		}
	}
}

func find_enabled(all_items []Optional) (enabled []int) {
	enabled = make([]int, 0, len(all_items))
	for k, item := range all_items {
		if item.Enabled() {
			enabled = append(enabled, k)
		}
	}
	return enabled
}

func copy_enabled[Slice ~[]E, E any](ref Slice, valid []int) (copy Slice) {
	if len(valid) == len(ref) {
		return ref
	}
	copy = make(Slice, 0, len(valid))
	for _, copy_idx := range valid {
		copy = append(copy, ref[copy_idx])
	}
	return copy
}
