/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"fmt"
	"slices"

	. "jotego/jtframe/xmlnode"
)

func add_rom(parent *XMLNode, rom MameROM) *XMLNode {
	n := parent.AddNode("part").AddAttr("name", rom.Name)
	if len(rom.Crc) > 0 {
		n.AddAttr("crc", rom.Crc)
	}
	return n
}

const defaultROMFill byte = 0xff

func (reg_cfg *RegCfg) fillByte() byte {
	if reg_cfg.Fill == nil {
		return defaultROMFill
	}
	return *reg_cfg.Fill
}

func fill_upto(pos *int, fillto int, parent *XMLNode, fill byte) int {
	if fillto == 0 {
		return 0
	}
	delta := fillto - *pos
	if delta <= 0 {
		return delta
	}
	// fmt.Printf("fill_upto: at %x, upto %x, delta=%x\n", *pos, fillto, delta)
	parent.AddNode("part", fmt.Sprintf(" %02X", fill)).AddAttr("repeat", fmt.Sprintf("0x%X", delta))
	*pos = fillto
	return delta
}

func find_region_cfg(machine *MachineXML, regname string, cfg Mame2MRA) *RegCfg {
	var best *RegCfg
	var pattern *RegCfg
	for k, each := range cfg.ROM.Regions {
		m := each.Match(machine)
		if m == 0 {
			continue
		}
		if each.EffName() == regname {
			if m == 3 {
				best = &cfg.ROM.Regions[k]
				break
			} else if m == 2 || (m == 1 && best == nil) {
				best = &cfg.ROM.Regions[k]
			}
			continue
		}
		if each.HasRegionPattern() && each.MatchRegion(regname) {
			if m == 3 {
				pattern = &cfg.ROM.Regions[k]
				break
			} else if m == 2 || (m == 1 && pattern == nil) {
				pattern = &cfg.ROM.Regions[k]
			}
		}
	}
	if best != nil {
		return best
	}
	if pattern != nil {
		return pattern
	}
	// the region does not have a configuration in the TOML file, set a default one:
	if cfg.verbose {
		fmt.Printf("%s: using blank configuration for ROM regions %s\n", machine.Name, regname)
	}
	best = &RegCfg{
		Name: regname,
	}
	return best
}

func get_reverse(reg_cfg *RegCfg, name string) bool {
	for _, k := range reg_cfg.Overrules {
		if slices.Contains(k.Names, name) {
			// fmt.Printf("Reverse overruled for %s\n",name)
			return k.Reverse
		}
	}
	return reg_cfg.Reverse
}

func get_reverse_width(reg_cfg *RegCfg, name string, width int) bool {
	rev_w := reg_cfg.Reverse_only == nil || len(reg_cfg.Reverse_only) == 0
	for _, each := range reg_cfg.Reverse_only {
		if width == each {
			rev_w = true
		}
	}
	for _, k := range reg_cfg.Overrules {
		if slices.Contains(k.Names, name) {
			// fmt.Printf("Reverse overruled for %s\n",name)
			return k.Reverse
		}
	}
	return reg_cfg.Reverse && rev_w
}

func get_reverse_group(reg_cfg *RegCfg, roms []MameROM) bool {
	reverse := get_reverse(reg_cfg, roms[0].Name)
	if roms[0].group == 0 {
		reverse = get_reverse_width(reg_cfg, roms[0].Name, 16)
	}
	for _, each := range roms[1:] {
		cur_reverse := get_reverse(reg_cfg, each.Name)
		if each.group == 0 {
			cur_reverse = get_reverse_width(reg_cfg, each.Name, 16)
		}
		if cur_reverse != reverse {
			return reg_cfg.Reverse
		}
	}
	return reverse
}

// if the region is marked for a blank at this point returns its length
// otherwise, zero
func is_blank(curpos int, reg string, machine *MachineXML, cfg Mame2MRA) (blank_len int) {
	blank_len = 0
	offset := 0
	for _, each := range cfg.ROM.Blanks {
		if each.Match(machine) > 0 && reg == each.Region {
			offset = each.Offset
			blank_len = each.Len
		}
	}
	if offset != 0 && offset == curpos {
		return blank_len
	} else {
		return 0
	}
}

func (reg_cfg *RegCfg) parse_parts(p *XMLNode, roms []MameROM) (int, error) {
	dumped := 0
	n := p
	if e := reg_cfg.check_width_vs_parts(); e != nil {
		return 0, e
	}
	mask := 0
	if reg_cfg.Width > 8 {
		switch reg_cfg.Width {
		case 16:
			mask = 0x3
		case 32:
			mask = 0xf
		case 64:
			mask = 0xff
		default:
			{
				msg := fmt.Sprintf("Unexpected value of width %d", reg_cfg.Width)
				return 0, fmt.Errorf("%s", msg)
			}
		}
		if mask != 0 {
			n = reg_cfg.add_interleave(p)
		}
	}
	mapped := 0
	for k, _ := range reg_cfg.Parts {
		if (mapped&mask) == mask && mask != 0 {
			n = reg_cfg.add_interleave(p)
			mapped = 0
		}
		each := &reg_cfg.Parts[k]
		m := n.AddNode("part").AddAttr("name", each.Name)
		m.AddAttr("crc", each.Crc)
		if each.Map != "" {
			m.AddAttr("map", each.Map)
			for k, char := range each.Map {
				if char != '0' {
					mapped |= 1 << k
				}
			}
		}
		if each.Length == 0 {
			if e := each.get_size_from_mame(roms); e != nil {
				return dumped, fmt.Errorf("While parsing region %s: %w", reg_cfg.Name, e)
			}
		} else {
			e := each.verify_size(roms)
			if e != nil {
				return dumped, fmt.Errorf("While parsing region %s: %w", reg_cfg.Name, e)
			}
		}
		m.AddAttr("length", fmt.Sprintf("0x%X", each.Length))
		if each.Offset != 0 {
			m.AddAttr("offset", fmt.Sprintf("0x%X", each.Offset))
		}
		dumped += each.Length
	}
	return dumped, reg_cfg.check_parts_consistency()
}

func (reg_cfg *RegCfg) add_interleave(p *XMLNode) *XMLNode {
	return p.AddNode("interleave").AddAttr("output", fmt.Sprintf("%d", reg_cfg.Width))
}

func (part *RegParts) get_size_from_mame(roms []MameROM) error {
	idx := part.find_rom(roms)
	if idx == -1 {
		return part.error_unknown_rom()
	}
	part.Length = roms[idx].Size
	return nil
}

func (reg_cfg *RegCfg) check_parts_consistency() error {
	for k := 1; k < len(reg_cfg.Parts); k++ {
		if reg_cfg.Parts[k].equivalent_size() != reg_cfg.Parts[k-1].equivalent_size() {
			msg := fmt.Sprintf("Different length for parts %s (%X) and %s (%X) in region %s",
				reg_cfg.Parts[k-1].Name, reg_cfg.Parts[k-1].Length,
				reg_cfg.Parts[k].Name, reg_cfg.Parts[k].Length, reg_cfg.Name)
			return fmt.Errorf("%s", msg)
		}
	}
	return nil
}

func (part *RegParts) equivalent_size() int {
	if part.Map == "" {
		return part.Length
	}
	times := 0
	for _, char := range part.Map {
		if char != '0' {
			times++
		}
	}
	if times == 0 {
		return 0
	}
	return part.Length / times
}

func (part *RegParts) find_rom(all_roms []MameROM) (k int) {
	for k, rom := range all_roms {
		if part.Name == rom.Name || part.Crc == rom.Crc {
			return k
		}
	}
	return -1
}

func (part *RegParts) verify_size(roms []MameROM) error {
	idx := part.find_rom(roms)
	if idx == -1 {
		return part.error_unknown_rom()
	}
	if part.Length+part.Offset > roms[idx].Size {
		return fmt.Errorf("ROM length+offset set in TOML for ROM %s as 0x%X, but the file is only 0x%X in MAME", part.Name, part.Length+part.Offset, roms[idx].Size)
	}
	return nil
}

func (part *RegParts) error_unknown_rom() error {
	return fmt.Errorf("Unknown ROM length for ROM %s (CRC %s)", part.Name, part.Crc)
}

func (cfg *RegCfg) check_width_vs_parts() error {
	bytemap_len := 0
	for _, part := range cfg.Parts {
		if this_len := len(part.Map); this_len > bytemap_len {
			bytemap_len = this_len
		}
	}
	derived_width := bytemap_len * 8
	if cfg.Width == 0 {
		cfg.Width = derived_width
	} else if cfg.Width != derived_width {
		msg := fmt.Sprintf("Expected interleave of width %d for region %s", derived_width, cfg.Name)
		return fmt.Errorf("%s", msg)
	}
	return nil
}
