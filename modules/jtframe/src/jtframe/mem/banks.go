/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-9-2022 */

package mem

import (
	"fmt"
	"log"
	"os"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
	"jotego/jtframe/mra"
)

func bankOffset(cfg *MemConfig, corename string) (e error) {
	mra_cfg, e := mra.ParseTomlFile(corename)
	if e != nil {
		if os.IsNotExist(e) {
			return nil
		}
		return e
	}
	if len(mra_cfg.Header.Offset.Regions) == 0 {
		return nil
	}
	cfg.Balut = 1
	cfg.BalutEntries = len(mra_cfg.Header.Offset.Regions)
	cfg.Lutsh = mra_cfg.Header.Offset.Bits
	cfg.BalutReverse = mra_cfg.Header.Offset.Reverse
	cfg.header_regions = mra_cfg.Header.Offset.Regions
	return nil
}

func (cfg *MemConfig) check_sdram() error {
	cfg.SDRAM.Tag_ram = macros.IsSet("JTFRAME_SDRAM96")
	if len(cfg.SDRAM.Banks) > 0 && len(cfg.SDRAM.Cache_lanes) > 0 {
		return fmt.Errorf("jtframe mem: sdram.banks and sdram.cache-lanes cannot be defined at the same time")
	}
	if len(cfg.SDRAM.Banks) > 0 {
		if cfg.SDRAM.Big_endian {
			return fmt.Errorf("jtframe mem: sdram.big_endian is only valid with sdram.cache-lanes")
		}
		return cfg.check_banks()
	}
	if err := cfg.check_cache_lanes(); err != nil {
		return err
	}
	cfg.mark_all_banks_unused()
	return nil
}

func (cfg *MemConfig) check_banks() error {
	// Check that the arguments make sense
	if len(cfg.SDRAM.Banks) > 4 || len(cfg.SDRAM.Banks) == 0 {
		return fmt.Errorf("jtframe mem: the number of banks must be between 1 and 4 but %d were found.", len(cfg.SDRAM.Banks))
	}
	bad := false
	if cfg.Balut == 0 {
		for bank_count := 1; bank_count < 4; bank_count++ {
			if len(cfg.SDRAM.Banks) > bank_count {
				bank_str := fmt.Sprintf("JTFRAME_BA%d", bank_count)
				bad = bad || report_bad_int(bank_str+"_START")
				wen_macro := bank_str + "_WEN"
				for _, bank_bus := range cfg.SDRAM.Banks[bank_count].Buses {
					if bank_bus.Rw {
						if !macros.IsSet(wen_macro) {
							fmt.Printf("Missing %s. Define it if using bank %d for R/W access\n", wen_macro, bank_count)
							bad = true
						}
					}
				}
			}

		}
	} else {
		if !macros.IsInt("JTFRAME_HEADER") {
			fmt.Println(`Missing JTFRAME_HEADER but the SDRAM banks are pointing to a region.
Set JTFRAME_HEADER in macros.def and define a [header.offset] in mame2mra.toml`)
		}
	}
	if bad {
		return fmt.Errorf("Errors detected in SDRAM definition in mem.yaml")
	}

	// Check that the required files are available
	for k, each := range cfg.SDRAM.Banks {
		total_slots := len(each.Buses)
		if total_slots == 0 {
			continue
		}
		total_ram := 0
		for bus_idx := range cfg.SDRAM.Banks[k].Buses {
			bus := &cfg.SDRAM.Banks[k].Buses[bus_idx]
			if _, e := ResolveSimfileDataWidth("SDRAM bus", bus.Name, bus.Data_width, bus.Simfile.Big_endian); e != nil {
				return fmt.Errorf("jtframe mem: %w", e)
			}
			if e := check_bank_cache(bus); e != nil {
				return e
			}
			if bus.Transform && total_slots > 2 {
				return fmt.Errorf("jtframe mem: SDRAM bus %s sets transform, only supported on banks with up to two buses", bus.Name)
			}
			if bus.Data_width == 64 {
				if !bus.Cache_large {
					return fmt.Errorf("jtframe mem: SDRAM bus %s uses data_width 64 but requires a string cache_size for the large cache", bus.Name)
				}
				len_macro := fmt.Sprintf("JTFRAME_BA%d_LEN", k)
				if !macros.IsInt(len_macro) || macros.GetInt(len_macro) != 64 {
					return fmt.Errorf("jtframe mem: SDRAM bus %s uses data_width 64 but requires %s=64", bus.Name, len_macro)
				}
			}
			if bus.Rw {
				total_ram++
			}
		}
		filename := "jtframe_"
		if total_ram > 0 {
			filename += fmt.Sprintf("ram%d_", total_ram)
		} else {
			filename += "rom_"
		}
		filename += fmt.Sprintf("%dslot", total_slots)
		if total_slots > 1 {
			filename += "s"
		}
		filename += ".v"
		// Check that the file exists
		fullname := common.FrameworkPath("hdl", "sdram", filename)
		f, err := os.Open(fullname)
		if err != nil {
			return fmt.Errorf("jtframe mem: mem.yaml requires the file %s. But this module doesn't exist.\nChecked in %s",
				filename, fullname)
		}
		if total_ram > 4 {
			log.Printf("jtframe mem: bank %d uses %d slots. For better performance balances the load so no bank gets more than 4 slots.", k, total_slots)
		}
		f.Close()
	}
	for k := range 4 {
		// Mark each bank as used or unused
		if k < len(cfg.SDRAM.Banks) {
			cfg.Unused[k] = len(cfg.SDRAM.Banks[k].Buses) == 0
		} else {
			cfg.Unused[k] = true
		}
	}
	return nil
}

func check_bank_cache(bus *SDRAMBus) error {
	bus.Cache_large = false
	if bus.Transform {
		if _, ok := bus.Cache_size.(string); !ok {
			return fmt.Errorf("jtframe mem: SDRAM bus %s transform requires a string cache_size (large cache)", bus.Name)
		}
	}
	if bus.Cache_size == nil {
		return nil
	}
	switch value := bus.Cache_size.(type) {
	case int:
		if value < 0 {
			return fmt.Errorf("jtframe mem: SDRAM bus %s uses an invalid cache_size %d", bus.Name, value)
		}
		if bus.Rw && value != 0 {
			return fmt.Errorf("jtframe mem: SDRAM bus %s enables cache_size but is read/write", bus.Name)
		}
		return nil
	case string:
		size, e := ParseSize(value)
		if e != nil {
			return fmt.Errorf("jtframe mem: SDRAM bus %s uses an invalid cache_size %q", bus.Name, value)
		}
		if size < 1024 {
			return fmt.Errorf("jtframe mem: SDRAM bus %s cache_size must be at least 1kB", bus.Name)
		}
		if size&(size-1) != 0 {
			return fmt.Errorf("jtframe mem: SDRAM bus %s cache_size must be an exact power of two", bus.Name)
		}
		max_size := 0
		if bus.Addr_width >= 3 {
			max_size = 1 << (bus.Addr_width - 3)
		}
		if size > max_size {
			return fmt.Errorf("jtframe mem: SDRAM bus %s cache_size %d bytes exceeds one eighth of its %d-bit address space (%d bytes)", bus.Name, size, bus.Addr_width, max_size)
		}
		if bus.Rw {
			return fmt.Errorf("jtframe mem: SDRAM bus %s enables cache_size but is read/write", bus.Name)
		}
		bus.Cache_large = true
		bus.Cache_size = size
		return nil
	default:
		return fmt.Errorf("jtframe mem: SDRAM bus %s uses an invalid cache_size", bus.Name)
	}
}

func (cfg *MemConfig) mark_all_banks_unused() {
	for k := range 4 {
		cfg.Unused[k] = true
	}
}
