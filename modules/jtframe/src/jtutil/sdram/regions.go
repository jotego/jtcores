/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 26-11-2026 */

package sdram

import (
	"fmt"
	"os"

	"jotego/jtframe/macros"
	"jotego/jtframe/mem"
	"jotego/jtframe/mra"
)

// Places the ROM file according to the header tables of jtframe_dwnld in
// BALUT_MAP mode (mem.yaml region, download.prom). It mirrors the HDL:
// a byte at file offset A (without header) belongs to the last table entry k
// with A >= start[k], or to bank 0 offset 0 if there is none. An optional
// trailing entry marked FFFF has a threshold beyond the payload.
// A non-PROM entry places it at bank BA[k], byte address A-start[k]+OFS[k]. If the
// entry is interleaved by bit b, bit b of that address is added to the bank
// and removed from the address.
type region_loader struct {
	verbose  bool
	cfg      *mem.MemConfig
	rom      []byte
	header   int
	starts   []int
	absent   []bool
	ofs      []int
	banks    [][]byte
	bank_len int
	proms    map[string][]byte
}

func (r *sdram_run) extract_mapped(cfg *mem.MemConfig, hinfo mra.HeaderOffset, rom []byte) error {
	loader := region_loader{verbose: r.Verbose, cfg: cfg, rom: rom, header: macros.GetInt("JTFRAME_HEADER"),
		bank_len: sdram_bank_size(), proms: make(map[string][]byte)}
	if len(cfg.SDRAM.Banks) == 0 || len(cfg.SDRAM.Banks) > 4 {
		return fmt.Errorf("region requires between 1 and 4 SDRAM banks")
	}
	e := loader.read_table(hinfo)
	if e != nil {
		return e
	}
	e = loader.read_offsets()
	if e != nil {
		return e
	}
	loader.banks = make([][]byte, len(cfg.SDRAM.Banks))
	for k := range loader.banks {
		loader.banks[k] = make([]byte, loader.bank_len)
	}
	e = loader.place()
	if e != nil {
		return e
	}
	return loader.write_files()
}

// start of each entry, in bytes without header
func (loader *region_loader) read_table(hinfo mra.HeaderOffset) error {
	entries := loader.cfg.Region_map.Entries
	if hinfo.Start != 0 {
		return fmt.Errorf("region and download.prom need the header table at byte 0, but [header] offset.start is %d", hinfo.Start)
	}
	loader.starts = make([]int, len(entries))
	loader.absent = make([]bool, len(entries))
	for k, entry := range entries {
		word, e := header_word(loader.rom, k<<1, hinfo.Reverse, entry.Name)
		if e != nil {
			return e
		}
		loader.starts[k] = word << hinfo.Bits
		loader.absent[k], e = optional_region_absent(hinfo, entry.Name, word, len(loader.rom)-loader.header)
		if e != nil {
			return e
		}
		if loader.absent[k] {
			loader.starts[k] = len(loader.rom) - loader.header
		}
		if loader.verbose {
			fmt.Printf("%-4d %-20s start=%X bank=%d prom=%v ilv=%d\n", k, entry.Name,
				loader.starts[k], entry.Bank, entry.Prom, entry.Ilv)
		}
	}
	return nil
}

// OFS[k] in bytes, as the offset parameter truncated to the bank size
func (loader *region_loader) read_offsets() error {
	symbols := mem.ParamSymbols(loader.cfg.Params)
	loader.ofs = make([]int, len(loader.starts))
	for k, entry := range loader.cfg.Region_map.Entries {
		if entry.Offset == "" || entry.Prom {
			continue
		}
		words, e := eval_offset(entry.Offset, symbols)
		if e != nil {
			return fmt.Errorf("cannot evaluate offset %s for region %s: %w", entry.Offset, entry.Name, e)
		}
		loader.ofs[k] = (words << 1) & (loader.bank_len - 1)
	}
	return nil
}

func (loader *region_loader) place() error {
	const mask27 = 1<<27 - 1
	entries := loader.cfg.Region_map.Entries
	for addr := loader.header; addr < len(loader.rom); addr++ {
		file_addr := addr - loader.header
		sel := -1
		for k := range entries {
			if file_addr >= loader.starts[k] {
				sel = k
			}
		}
		if sel < 0 {
			e := loader.put(0, file_addr, loader.rom[addr])
			if e != nil {
				return e
			}
			continue
		}
		entry := entries[sel]
		if entry.Prom {
			loader.proms[entry.Name] = append(loader.proms[entry.Name], loader.rom[addr])
			continue
		}
		rel := (file_addr - (loader.starts[sel] - loader.ofs[sel])) & mask27
		bank := entry.Bank
		if entry.Ilv != 0 {
			keep := 1<<entry.Ilv - 1
			bank += (rel >> entry.Ilv) & 1
			rel = rel&keep | (rel>>1)&^keep
		}
		e := loader.put(bank, rel, loader.rom[addr])
		if e != nil {
			return e
		}
	}
	return nil
}

// banks come from the bus claims, checked by MakeRegionMap
func (loader *region_loader) put(bank, addr int, data byte) error {
	if addr >= loader.bank_len {
		return fmt.Errorf("ROM byte goes to address %X of bank %d, beyond the bank size %X", addr, bank, loader.bank_len)
	}
	addr ^= 1 // jtframe_download swaps the bytes
	loader.banks[bank][addr] = data
	return nil
}

func (loader *region_loader) write_files() error {
	for k, data := range loader.banks {
		e := os.WriteFile(sdram_bank_name(k), data, 0664)
		if e != nil {
			return e
		}
	}
	remove_stale_banks(len(loader.banks))
	for k, entry := range loader.cfg.Region_map.Entries {
		if !entry.Prom {
			continue
		}
		if loader.absent[k] {
			e := os.Remove(entry.Name)
			if e != nil && !os.IsNotExist(e) {
				return e
			}
			continue
		}
		e := os.WriteFile(entry.Name, loader.proms[entry.Name], 0664)
		if e != nil {
			return e
		}
	}
	return nil
}
