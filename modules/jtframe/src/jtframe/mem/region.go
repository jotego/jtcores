/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 26-11-2026 */

package mem

import (
	"fmt"
	"math/bits"
	"regexp"
	"slices"
	"strings"

	"jotego/jtframe/macros"
)

// Download destinations of the regions listed in [header] offset.regions
// (mame2mra.toml), taken from the SDRAM bus key region and from download.prom.
// They become the BALUT_MAP tables of jtframe_dwnld
type RegionMap struct {
	Enabled bool
	Entries []RegionEntry
	// Verilog values for the jtframe_dwnld parameters
	BA, OFS, PROM, ILV string
	Comment            string
}

type RegionEntry struct {
	Name   string
	Bank   int
	Offset string // parameter name with the offset in 16-bit words, as for SDRAM bus offsets. Blank for 0
	Prom   bool
	Ilv    int // address bit that selects the bank, 0 for no interleave
}

const region_map_max = 8

type region_claim struct {
	bus, offset string
	bank        int
	region      BusRegion
}

type region_mapper struct {
	cfg     *MemConfig
	regions []string // [header] offset.regions
	listed  map[string]bool
	prom    map[string]bool
	claims  map[string][]region_claim
	rmap    RegionMap
}

var region_offset_re = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_]*$`)

// MakeRegionMap computes cfg.Region_map for tools that parse the mem.yaml with
// ParseFile (jtutil sdram), where regions is [header] offset.regions of the TOML file.
// Region_map.Enabled stays false if the core does not use region or download.prom
func (cfg *MemConfig) MakeRegionMap(regions []string) error {
	cfg.header_regions = regions
	return cfg.make_region_map()
}

func (cfg *MemConfig) make_region_map() error {
	mapper := region_mapper{cfg: cfg, regions: cfg.header_regions}
	if !mapper.in_use() {
		return nil
	}
	e := mapper.check_setup()
	if e != nil {
		return e
	}
	e = mapper.collect_claims()
	if e != nil {
		return e
	}
	e = mapper.collect_prom()
	if e != nil {
		return e
	}
	for _, name := range mapper.regions {
		entry, e := mapper.make_entry(name)
		if e != nil {
			return e
		}
		mapper.rmap.Entries = append(mapper.rmap.Entries, entry)
	}
	mapper.make_verilog()
	cfg.Region_map = mapper.rmap
	return nil
}

func (mapper *region_mapper) in_use() bool {
	if len(mapper.cfg.Download.Prom) > 0 {
		return true
	}
	for _, bank := range mapper.cfg.SDRAM.Banks {
		for _, bus := range bank.Buses {
			if bus.Region.Defined() {
				return true
			}
		}
	}
	return false
}

func (mapper *region_mapper) check_setup() error {
	if macros.IsSet("JTFRAME_SDRAM_XL") {
		return fmt.Errorf("jtframe mem: SDRAM bus region and download.prom are not supported with JTFRAME_SDRAM_XL")
	}
	if len(mapper.cfg.SDRAM.Cache_lanes) > 0 {
		return fmt.Errorf("jtframe mem: SDRAM bus region and download.prom cannot be used with sdram.cache-lanes")
	}
	if len(mapper.regions) == 0 {
		return fmt.Errorf("jtframe mem: SDRAM bus region and download.prom require [header] offset.regions in mame2mra.toml")
	}
	if len(mapper.regions) > region_map_max {
		return fmt.Errorf("jtframe mem: [header] offset.regions lists %d regions, but SDRAM bus region and download.prom support at most %d",
			len(mapper.regions), region_map_max)
	}
	// the gfx*_en ranges are built from file offsets and bank-start macros,
	// which do not describe a table-driven layout
	for _, bank := range mapper.cfg.SDRAM.Banks {
		for _, bus := range bank.Buses {
			if bus.Gfx != "" {
				return fmt.Errorf("jtframe mem: SDRAM bus %s uses gfx_sort, which cannot be used in a core with SDRAM bus region or download.prom", bus.Name)
			}
		}
	}
	mapper.listed = make(map[string]bool)
	for _, name := range mapper.regions {
		mapper.listed[name] = true
	}
	return nil
}

func (mapper *region_mapper) collect_claims() error {
	mapper.claims = make(map[string][]region_claim)
	for k, bank := range mapper.cfg.SDRAM.Banks {
		for _, bus := range bank.Buses {
			if !bus.Region.Defined() {
				continue
			}
			name := bus.Region.Name
			if !mapper.listed[name] {
				return fmt.Errorf("jtframe mem: SDRAM bus %s claims region %s, which is not listed in [header] offset.regions of mame2mra.toml",
					bus.Name, name)
			}
			if bus.Rw {
				return fmt.Errorf("jtframe mem: SDRAM bus %s is read/write and cannot claim region %s", bus.Name, name)
			}
			offset := strings.TrimSpace(bus.Offset)
			if offset != "" && !region_offset_re.MatchString(offset) {
				return fmt.Errorf("jtframe mem: SDRAM bus %s claims region %s, so its offset must be a parameter name, not %q",
					bus.Name, name, offset)
			}
			mapper.claims[name] = append(mapper.claims[name], region_claim{bus: bus.Name, offset: offset, bank: k, region: bus.Region})
		}
	}
	return nil
}

func (mapper *region_mapper) collect_prom() error {
	// names that the TOML does not list are ignored
	mapper.prom = make(map[string]bool)
	for _, name := range mapper.cfg.Download.Prom {
		if !mapper.listed[name] {
			continue
		}
		if claims := mapper.claims[name]; len(claims) > 0 {
			return fmt.Errorf("jtframe mem: region %s is listed in download.prom and claimed by SDRAM bus %s", name, claims[0].bus)
		}
		mapper.prom[name] = true
	}
	return nil
}

func (mapper *region_mapper) make_entry(name string) (entry RegionEntry, e error) {
	entry.Name = name
	if mapper.prom[name] {
		entry.Prom = true
		return entry, nil
	}
	claims := mapper.claims[name]
	if len(claims) == 0 {
		return entry, fmt.Errorf("jtframe mem: region %s of [header] offset.regions is neither claimed by an SDRAM bus nor listed in download.prom", name)
	}
	first := claims[0]
	if first.region.Interleave_bytes != 0 {
		return mapper.make_interleaved(entry, claims)
	}
	for _, each := range claims[1:] {
		if each.region.Interleave_bytes != 0 {
			return entry, fmt.Errorf("jtframe mem: region %s is claimed by SDRAM bus %s with interleave %s and by bus %s without it",
				name, each.bus, each.region.Interleave, first.bus)
		}
		if each.bank != first.bank || each.offset != first.offset {
			return entry, fmt.Errorf("jtframe mem: region %s is claimed by SDRAM buses %s (bank %d, offset %q) and %s (bank %d, offset %q). Bank and offset must agree",
				name, first.bus, first.bank, first.offset, each.bus, each.bank, each.offset)
		}
	}
	entry.Bank = first.bank
	entry.Offset = first.offset
	return entry, nil
}

func (mapper *region_mapper) make_interleaved(entry RegionEntry, claims []region_claim) (RegionEntry, error) {
	name := entry.Name
	first := claims[0]
	banks := make([]int, 0, 2)
	for _, each := range claims {
		if each.region.Interleave_bytes == 0 {
			return entry, fmt.Errorf("jtframe mem: region %s is claimed by SDRAM bus %s with interleave %s and by bus %s without it",
				name, first.bus, first.region.Interleave, each.bus)
		}
		if each.region.Interleave_bytes != first.region.Interleave_bytes {
			return entry, fmt.Errorf("jtframe mem: region %s is claimed by SDRAM bus %s with interleave %q and by bus %s with %q. The interleave size must agree",
				name, first.bus, first.region.Interleave, each.bus, each.region.Interleave)
		}
		if each.offset != "" {
			return entry, fmt.Errorf("jtframe mem: SDRAM bus %s claims region %s with interleave, so it cannot have an offset", each.bus, name)
		}
		if !slices.Contains(banks, each.bank) {
			banks = append(banks, each.bank)
		}
	}
	slices.Sort(banks)
	if len(banks) != 2 || banks[1]-banks[0] != 1 {
		return entry, fmt.Errorf("jtframe mem: interleaved region %s must be claimed in two adjacent banks, but it is claimed in banks %v",
			name, banks)
	}
	size := first.region.Interleave_bytes
	if size&(size-1) != 0 {
		return entry, fmt.Errorf("jtframe mem: SDRAM bus %s uses interleave %s for region %s, which is not a power of two", first.bus, first.region.Interleave, name)
	}
	bit := bits.TrailingZeros(uint(size))
	bank_aw := 23
	if macros.IsSet("JTFRAME_SDRAM_LARGE") {
		bank_aw = 24
	}
	if bit < 1 || bit >= bank_aw {
		return entry, fmt.Errorf("jtframe mem: SDRAM bus %s uses interleave %s for region %s. It must be between 2 bytes and the bank size (%d bytes)",
			first.bus, first.region.Interleave, name, 1<<bank_aw)
	}
	entry.Bank = banks[0]
	entry.Ilv = bit
	return entry, nil
}

// BALUT_OFS is in bytes: the word offset is cut to the slot address width (as
// the SDRAM slots do with offset[SDRAMW-2:0]) and shifted one bit left
func (mapper *region_mapper) make_verilog() {
	rmap := &mapper.rmap
	rmap.Enabled = true
	ba := make([]string, region_map_max)
	ofs := make([]string, region_map_max)
	ilv := make([]string, region_map_max)
	prom := 0
	comments := make([]string, 0, len(rmap.Entries))
	for k := range region_map_max {
		pos := region_map_max - 1 - k // Verilog concatenation starts with the last entry
		ba[pos], ofs[pos], ilv[pos] = "3'd0", "27'd0", "5'd0"
		if k >= len(rmap.Entries) {
			continue
		}
		entry := rmap.Entries[k]
		comment := fmt.Sprintf("%d %s: ", k, entry.Name)
		if entry.Prom {
			prom |= 1 << k
			comments = append(comments, comment+"PROM")
			continue
		}
		ba[pos] = fmt.Sprintf("3'd%d", entry.Bank)
		comment += fmt.Sprintf("bank %d", entry.Bank)
		if entry.Offset != "" {
			ofs[pos] = fmt.Sprintf("{{(27-SDRAMW){1'b0}},%s[SDRAMW-2:0],1'b0}", entry.Offset)
			comment += " @ " + entry.Offset
		}
		if entry.Ilv != 0 {
			ilv[pos] = fmt.Sprintf("5'd%d", entry.Ilv)
			comment += fmt.Sprintf("/%d interleaved by bit %d", entry.Bank+1, entry.Ilv)
		}
		comments = append(comments, comment)
	}
	rmap.BA = "{ " + strings.Join(ba, ",") + " }"
	rmap.OFS = "{ " + strings.Join(ofs, ",") + " }"
	rmap.ILV = "{ " + strings.Join(ilv, ",") + " }"
	rmap.PROM = fmt.Sprintf("8'b%08b", prom)
	rmap.Comment = strings.Join(comments, "; ")
}
