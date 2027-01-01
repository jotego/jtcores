/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"fmt"
	"math"
	"slices"
	"strconv"
	"strings"

	"jotego/jtframe/macros"
	. "jotego/jtframe/xmlnode"
)

// first XML node of a ROM region
type StartNode struct {
	node *XMLNode
	pos  int
}

func (this *StartNode) add_length(pos int) {
	if this.node == nil {
		return
	}
	lenreg := pos - this.pos
	if lenreg > 0 {
		bits_needed := int(math.Ceil(math.Log2(float64(lenreg))))
		length_message := fmt.Sprintf("%s - length 0x%X (%d bits)",
			this.node.GetName(), lenreg, bits_needed)
		this.node.Rename(length_message)
	}
}

func make_ROM(root *XMLNode, machine *MachineXML, cfg Mame2MRA, args *Args) error {
	if len(machine.Rom) == 0 {
		return nil
	}
	p := make_rom_parent_node(root, machine, cfg.Global.Zip.Alt)
	return make_rom_parts(p, machine, cfg, args)
}

func make_rom_parts(p *XMLNode, machine *MachineXML, cfg Mame2MRA, args *Args) error {
	_, err := layout_rom(p, machine, cfg, args)
	return err
}

// layout_rom returns the complete download length. Region offsets and pos
// start after the header, which already includes any embedded regions.
func layout_rom(p *XMLNode, machine *MachineXML, cfg Mame2MRA, args *Args) (int, error) {
	// A nil output node requests the size only. Reuse the same region
	// layout, without assembling firmware or applying patches.
	measure := p == nil
	if measure {
		p = new(XMLNode)
	}
	if args.Verbose {
		fmt.Println("Parsing ", machine.Name)
	}
	sorted_regs := make(map[string]bool)
	for _, r := range cfg.ROM.Order {
		sorted_regs[r] = true
	}
	regions, embed_count := split_embedded_regions(collect_rom_regions(machine.Rom, cfg, machine), cfg.Header.Embed)
	header := cfg.Header.MakeNode(p)
	pos := 0
	reg_offsets := make(map[string]int)

	var previous StartNode
	for reg_k, reg := range regions {
		if reg_k == embed_count { // embedded regions end here: the stream restarts at zero
			header.embedded = pos
			pos = 0
		}
		if slices.Contains(cfg.Header.Offset.Optional, reg) {
			for _, rom := range machine.Rom {
				if rom.Region == reg {
					return 0, fmt.Errorf("generated region %s conflicts with a MAME region", reg)
				}
			}
			continue // supplied separately by the selected variant
		}
		reg_cfg := find_region_cfg(machine, reg, cfg)
		if reg_cfg.Skip || reg_cfg.Name == "nvram" {
			continue
		}
		// Warn about unsorted regions
		_, sorted := sorted_regs[reg]
		if !sorted && reg_k >= embed_count {
			fmt.Printf("\tunlisted region for sorting %s in %s\n", reg, machine.Name)
		}
		reg_roms, e := reg_cfg.extract_region(machine.Rom, cfg.ROM.Remove)
		if e != nil {
			return 0, e
		}
		// Do not skip empty regions, in case they have a minimum length to fill
		// Proceed with the ROM listing
		if delta := fill_upto(&pos, reg_cfg.start, p); delta < 0 {
			if len(reg_roms) != 0 {
				fixed_start := reg_cfg.start - delta
				fmt.Printf(
					"%-10s (%s) start offset overcome by 0x%X. Try using 0x%X\n",
					machine.Name, reg, -delta, fixed_start)
			}
		}
		sdram_bank_comment(p, pos, macros.CopyToMap())
		// comment with start and length of region
		previous.add_length(pos)
		previous.node = p.AddComment(fmt.Sprintf("%s - starts at 0x%X", reg, pos))
		previous.pos = pos
		start_pos := pos

		// Skip regions with "nodump" ROMs
		if is_rom_dump_missing(reg_roms) {
			if measure && reg_cfg.Custom.Dev != "" {
				if reg_cfg.Len <= 0 {
					return 0, fmt.Errorf("missing length for custom region %s", reg)
				}
				fill_upto(&pos, start_pos+reg_cfg.Len, p)
			} else if parse_custom(reg_cfg, p, machine, &pos, args) {
				fill_upto(&pos, start_pos+reg_cfg.Len, p)
			} else {
				p.AddComment(fmt.Sprintf("Skipping region %s because there is no dump known",
					reg_cfg.EffName()))
			}
			continue
		}

		if reg_k >= embed_count {
			reg_offsets[reg] = pos
		}
		for _, index := range reg_cfg.Sequence {
			if index < 0 {
				return 0, fmt.Errorf("region %s: negative ROM sequence index %d", reg, index)
			}
		}
		if args.Verbose {
			fmt.Printf("\tbefore sorting %s:\n\t%v\n", reg_cfg.Name, reg_roms)
		}
		reg_roms = apply_sort(reg_cfg, reg_roms)
		if args.Verbose {
			fmt.Println("\tafter sorting:\n\t", reg_roms)
		}
		parts, e := make_region_parts(reg, reg_cfg, reg_roms, machine, cfg)
		if e != nil {
			return 0, e
		}
		if reg_cfg.Mirror {
			reg_len := derive_region_length(reg_cfg, start_pos, reg_k, regions, machine, cfg)
			pos += parts.mirror_into(p, reg_len)
		} else {
			pos += parts.copy_into(p)
		}
		fill_upto(&pos, start_pos+reg_cfg.Len, p)
	}
	if embed_count == len(regions) && embed_count > 0 {
		header.embedded = pos
		pos = 0
	}
	previous.add_length(pos)
	make_devROM(p, machine, cfg, &pos)
	if e := append_optional_regions(p, machine, cfg, args, &pos, reg_offsets); e != nil {
		return 0, e
	}
	if measure {
		return pos + cfg.Header.len, nil
	}
	p.AddComment(fmt.Sprintf("Total 0x%X bytes - %d kBytes", pos, pos>>10))
	make_patches(p, machine, cfg, args)
	if e := cfg.Header.FillData(header, reg_offsets, pos, machine); e != nil {
		return 0, e
	}
	return pos + cfg.Header.len, nil
}

func append_optional_regions(p *XMLNode, machine *MachineXML, cfg Mame2MRA, args *Args, pos *int, offsets map[string]int) error {
	key := rom_region_key{setname: machine.Name, altversion: args.cur_alt_version}
	for supplied := range cfg.ROM.region_data {
		if supplied.setname == key.setname && supplied.altversion == key.altversion &&
			!slices.Contains(cfg.Header.Offset.Optional, supplied.region) {
			return fmt.Errorf("generated region %s is missing from header.offset.optional", supplied.region)
		}
	}
	for _, name := range cfg.Header.Offset.Optional {
		key.region = name
		data, found := cfg.ROM.region_data[key]
		if !found {
			continue
		}
		reg := find_region_cfg(machine, name, cfg)
		if reg.Skip || len(data) == 0 || (reg.Len != 0 && len(data) > reg.Len) {
			return fmt.Errorf("invalid size 0x%X for generated region %s (configured size 0x%X)", len(data), name, reg.Len)
		}
		if fill_upto(pos, reg.start, p) < 0 {
			return fmt.Errorf("generated region %s start 0x%X overlaps prior bytes through 0x%X", name, reg.start, *pos-1)
		}
		start := *pos
		offsets[name] = start
		comment := StartNode{node: p.AddComment(fmt.Sprintf("%s - starts at 0x%X", name, start)), pos: start}
		p.AddNode("part").SetText(hexdump(data, 16)).SetIndent()
		*pos += len(data)
		fill_upto(pos, start+reg.Len, p)
		comment.add_length(*pos)
	}
	return nil
}

type region_parts struct {
	node   XMLNode
	length int // length of the parts, without filling or repetition
}

func make_region_parts(reg string, reg_cfg *RegCfg, reg_roms []MameROM, machine *MachineXML, cfg Mame2MRA) (parts region_parts, e error) {
	parts.node = MakeNode("parts")
	if len(reg_cfg.Parts) != 0 {
		if parts.length, e = reg_cfg.parse_parts(&parts.node, reg_roms); e != nil {
			return parts, e
		}
	} else if reg_cfg.Singleton {
		// Singleton interleave case
		if reg_cfg.Width != 16 && reg_cfg.Width != 32 {
			return parts, fmt.Errorf("region %s: singleton only supported for width 16 and 32", reg)
		}
		parts.length += parse_singleton(reg_roms, reg_cfg, &parts.node)
	} else {
		split_offset, split_minlen := is_split(reg, machine, cfg)
		// Regular interleave case
		if reg_cfg.Frac.Parts != 0 {
			if reg_cfg.Frac.Parts < 0 || reg_cfg.Frac.Bytes <= 0 || reg_cfg.Frac.Parts%reg_cfg.Frac.Bytes != 0 || (reg_cfg.Frac.Parts/reg_cfg.Frac.Bytes)%2 != 0 {
				return parts, fmt.Errorf("region %s: invalid frac parts/bytes", reg)
			}
			missing := reg_cfg.Frac.Parts - len(reg_roms)%reg_cfg.Frac.Parts
			if missing != reg_cfg.Frac.Parts && len(reg_roms) < missing {
				return parts, fmt.Errorf("region %s: too few ROMs for frac parts", reg)
			}
			parts.length += make_frac(&parts.node, reg_cfg, reg_roms)
		} else if (reg_cfg.Width != 0 && reg_cfg.Width != 8) && len(reg_roms) > 1 {
			if reg_cfg.Width < 8 || reg_cfg.Width%8 != 0 {
				return parts, fmt.Errorf("region %s: invalid width %d", reg, reg_cfg.Width)
			}
			e = parse_regular_interleave(split_offset, reg, reg_roms, reg_cfg, &parts.node, machine, cfg, &parts.length)
			if e != nil {
				return parts, e
			}
		} else if reg_cfg.Width <= 8 || len(reg_roms) == 1 {
			parse_straight_dump(split_offset, split_minlen, reg, reg_roms, reg_cfg, &parts.node, machine, cfg, &parts.length)
		} else {
			return parts, fmt.Errorf("Error: don't know how to parse region %s (%d roms) in %s\n",
				reg_cfg.Name, len(reg_roms), machine.Name)
		}
	}
	return parts, nil
}

func derive_region_length(reg_cfg *RegCfg, start_pos, reg_k int, regions []string, machine *MachineXML, cfg Mame2MRA) int {
	if has_explicit_length := reg_cfg.Len != 0; has_explicit_length {
		return reg_cfg.Len
	}
	// derive from the start of the next region
	if is_not_last := reg_k < len(regions)-1; is_not_last {
		next_reg := find_region_cfg(machine, regions[reg_k+1], cfg)
		if this_len := next_reg.start - start_pos; this_len > 0 {
			return this_len
		}
	}
	const unknown_length = 0
	return unknown_length
}

func (parts *region_parts) mirror_into(p *XMLNode, reg_len int) (pos int) {
	if reg_len <= 0 {
		reg_len = parts.length
	}
	for copied := 0; (reg_len-copied) >= parts.length && parts.length > 0; copied += parts.length {
		pos += parts.copy_into(p)
	}
	return pos
}

func (parts *region_parts) copy_into(p *XMLNode) int {
	p.CopyChildren(&parts.node)
	return parts.length
}

func make_rom_parent_node(root *XMLNode, machine *MachineXML, altzip string) (p *XMLNode) {
	p = root.AddNode("rom").AddAttr("index", "0")
	zip_name := make_zip_name(machine, altzip)
	p.AddAttr("zip", zip_name)
	p.AddAttr("md5", "None") // We do not know the value yet
	if macros.IsSet("JTFRAME_MR_DDRLOAD") {
		p.AddAttr("address", "0x30000000")
	}
	return p
}

func make_zip_name(machine *MachineXML, altzip string) string {
	zipname := machine.Name + ".zip"
	if len(machine.Cloneof) > 0 {
		zipname += "|" + machine.Cloneof + ".zip"
	}
	if len(altzip) > 0 {
		zipname += "|" + altzip
	}
	return zipname
}

func add_unlisted_regions(machine_roms []MameROM, initial_regions []string) (regions []string) {
	regions = initial_regions
	cur_region := ""
	for _, rom := range machine_roms {
		if cur_region != rom.Region {
			cur_region = rom.Region
			if !slices.Contains(initial_regions, cur_region) {
				regions = append(regions, cur_region)
			}
		}
	}
	return regions
}

// Moves the regions to be embedded in the header to the front. The count is
// of the ones present in the machine
func split_embedded_regions(regions, embed []string) ([]string, int) {
	if len(embed) == 0 {
		return regions, 0
	}
	front := make([]string, 0, len(regions))
	for _, each := range embed {
		if slices.Contains(regions, each) {
			front = append(front, each)
		}
	}
	rest := make([]string, 0, len(regions))
	for _, each := range regions {
		if !slices.Contains(embed, each) {
			rest = append(rest, each)
		}
	}
	return append(front, rest...), len(front)
}

func collect_rom_regions(machine_roms []MameROM, cfg Mame2MRA, machine *MachineXML) []string {
	all_regions := add_unlisted_regions(machine_roms, cfg.ROM.Order)
	merged := make([]string, 0, len(all_regions))
	seen_patterns := make(map[string]bool)
	for _, reg := range all_regions {
		reg_cfg := find_region_cfg(machine, reg, cfg)
		if !reg_cfg.HasRegionPattern() {
			merged = append(merged, reg)
			continue
		}
		eff_name := reg_cfg.EffName()
		if seen_patterns[eff_name] {
			continue
		}
		seen_patterns[eff_name] = true
		merged = append(merged, reg)
	}
	return merged
}

func is_rom_dump_missing(reg_roms []MameROM) bool {
	for _, each := range reg_roms {
		if each.Status == "nodump" {
			return true
		}
	}
	return false
}

// sdram_bank_comment marks where the SDRAM banks and the ROM regions named
// by *_START macros start. Comments for macros at the same position are
// sorted by name, so they do not depend on map order
func sdram_bank_comment(root *XMLNode, pos int, macros map[string]string) {
	names := make([]string, 0, 16)
	for k := range macros {
		if strings.HasSuffix(k, "_START") {
			names = append(names, k)
		}
	}
	slices.Sort(names)
	for _, k := range names {
		start, _ := strconv.ParseInt(macros[k], 0, 32)
		if start == 0 {
			continue
		}
		// add the comment only once
		if int(start) == pos && root.MatchChild(func(n *XMLNode) bool { return k == n.GetName() }) == nil {
			root.AddComment(k)
		}
	}
}

func make_patches(root *XMLNode, machine *MachineXML, cfg Mame2MRA, args *Args) {
	header := macros.GetInt("JTFRAME_HEADER")
	comment := fmt.Sprintf("Adding %d bytes to the patch offset to make up for the MRA header", header)
	warned := root.Child(comment) != nil
	for _, each := range cfg.ROM.Patches {
		if each.Match(machine) == 0 || (!each.shared && patch_is_skipped(each.Altversion, args.cur_alt_version)) {
			continue
		}
		if header != 0 && !warned {
			warned = true
			root.AddComment(comment)
		}
		// apply the patch
		root.AddNode("patch", each.Data).AddAttr("offset", fmt.Sprintf("0x%X", each.Offset+header))
	}
}

func patch_is_skipped(patch_altversion, selected_altversion string) bool {
	if selected_altversion == "" {
		return patch_altversion != ""
	}
	return patch_altversion != selected_altversion
}
