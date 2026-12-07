/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"fmt"
	"strconv"

	. "jotego/jtframe/xmlnode"
)

func reg_used(reg_roms []MameROM) bool {
	for _, each := range reg_roms {
		if each.used < each.Size {
			return false
		}
	}
	return true
}

func parse_regular_interleave(split_offset int, reg string,
	reg_roms []MameROM, reg_cfg *RegCfg, p *XMLNode,
	machine *MachineXML, cfg Mame2MRA, pos *int) error {
	if cfg.verbose {
		fmt.Printf("Regular interleave for %s (%s)\n", reg_cfg.Name, machine.Name)
	}
	if split_offset != 0 {
		if cfg.verbose {
			fmt.Printf("\tsplit at %X\n", split_offset)
		}
		// Split the ROMs in two
		base := reg_roms
		reg_roms = make([]MameROM, 0, len(base)*2)
		for _, each := range base {
			each.Size /= 2
			each.show_len = true
			reg_roms = append(reg_roms, each)
		}
		// second half
		for _, each := range base {
			each.Size /= 2
			each.Offset += split_offset
			each.show_len = true
			each.add_offset = each.Size
			each.split_offset = split_offset
			reg_roms = append(reg_roms, each)
		}
	}
	return make_interleave_groups(reg, reg_roms, reg_cfg, p, machine, cfg, pos)
}

func make_interleave_groups(reg string,
	reg_roms []MameROM, reg_cfg *RegCfg, p *XMLNode,
	machine *MachineXML, cfg Mame2MRA, pos *int) error {
	if cfg.verbose {
		fmt.Printf("\tRegular interleave for %s (%s)\n", reg_cfg.Name, machine.Name)
	}
	if len(reg_roms) == 0 {
		return nil
	}
	start_pos := *pos
	if !reg_cfg.No_offset {
		// Try to determine from the offset the word-length of each ROM
		// as well as the isolated ones
		// fmt.Println("Parsing ", reg_cfg.Name)
		rom_offset := reg_roms[0].Offset &^ 0xf
		old_pos := *pos
	main_loop:
		for {
			sel := make([]int, 0, 16)
			for k := range reg_roms {
				if cfg.verbose {
					fmt.Printf("%12s (%s) - %05X <? %X - %X/%X", reg_roms[k].Name,
						reg_roms[k].Region,
						reg_roms[k].Offset, rom_offset,
						reg_roms[k].used, reg_roms[k].Size)
				}
				if (reg_roms[k].Offset&^0xf) <= rom_offset &&
					reg_roms[k].used < reg_roms[k].Size {
					sel = append(sel, k)
					if cfg.verbose {
						fmt.Printf("   * ")
					}
				}
				if cfg.verbose {
					fmt.Println("")
				}
			}
			if len(sel) == 0 {
				if reg_used(reg_roms) {
					break
				}
				// move the offset to the first unused ROM
				for _, each := range reg_roms {
					if each.used == 0 {
						rom_offset = each.Offset
						if cfg.verbose {
							fmt.Printf("Moved offset to %X\n", rom_offset)
						}
						continue main_loop
					}
				}
				fmt.Printf("Don't know how to parse all ROMs")
				break
			}
			// Sort by offset LSB, because if a ROM comes from a previous
			// group, it will appear as the first one unless we sort it
			for i := 0; i < len(sel); i++ {
				for j := i + 1; j < len(sel); j++ {
					if (reg_roms[sel[j]].Offset & 0xf) < (reg_roms[sel[i]].Offset & 0xf) {
						aux := sel[j]
						sel[j] = sel[i]
						sel[i] = aux
					}
				}
			}
			group_size := reg_roms[sel[0]].Size
			//wlen_min := 1
			reg_roms[sel[0]].wlen = 1 // for len(sel)==1
			if len(sel) > 1 {
				// Mark the width in bytes of each ROM
				last := sel[len(sel)-1]
				reg_roms[last].wlen = (reg_cfg.Width / 8) - (reg_roms[last].Offset & 0xf)
				for j := len(sel) - 2; j >= 0; j-- {
					reg_roms[sel[j]].wlen = (reg_roms[sel[j+1]].Offset - reg_roms[sel[j]].Offset) & 0xf
				}
				// Check that widths make sense
				for j := 0; j < len(sel); j++ {
					if reg_roms[sel[j]].wlen == 0 || (reg_roms[sel[j]].wlen != 1 && (reg_roms[sel[j]].wlen%2) != 0) {
						fmt.Printf("Bad number of ROMs for interleave in %s, region %s (%s)\n",
							machine.Name, reg_cfg.Name, machine.Description)
						for k := 0; k < len(sel); k++ {
							fmt.Printf("%12s (%s) - %d\n", reg_roms[sel[k]].Name,
								reg_roms[sel[k]].Region,
								reg_roms[sel[k]].wlen)
						}
						return fmt.Errorf("bad ROM width for interleave in %s, region %s", machine.Name, reg_cfg.Name)
					}
				}
				// Create the mapstr
				aux := 0
				for k := 0; k < len(sel); k++ {
					r := &reg_roms[sel[k]]
					r.mapstr = ""
					for j := r.wlen; j > 0; j-- {
						r.mapstr = r.mapstr + strconv.Itoa(j)
					}
					for j := 0; j < aux; j++ {
						r.mapstr += "0"
					}
					for j := len(r.mapstr); j < (reg_cfg.Width >> 3); j++ {
						r.mapstr = "0" + r.mapstr
					}
					aux += r.wlen
				}
				// Find the size of the smallest ROM
				group_size = 0
				//wlen_min   = reg_roms[sel[0]].wlen
				reg_roms[sel[0]].group = 1
				for j := 0; j < len(sel); j++ {
					jsize := (reg_roms[sel[j]].Size - reg_roms[sel[j]].used) / reg_roms[sel[j]].wlen
					if j == 0 || group_size > jsize {
						group_size = jsize
						// fmt.Printf("group_size=%X (%s)\n",jsize,reg_roms[sel[j]].Name)
						//wlen_min   = reg_roms[sel[j]].wlen
					}
					reg_roms[sel[j]].group = 1
				}
			}
			// Create new array for this group
			new_group := make([]MameROM, 0, len(sel))
			if cfg.verbose {
				fmt.Printf("New group. group_size=%X at pos=%X\n", group_size, *pos)
			}
			for j := 0; j < len(sel); j++ {
				if cfg.verbose {
					fmt.Printf("\t%12s (%s) - %d - %s\n", reg_roms[sel[j]].Name,
						reg_roms[sel[j]].Region,
						reg_roms[sel[j]].wlen, reg_roms[sel[j]].mapstr)
				}
				reg_roms[sel[j]].clen = group_size * reg_roms[sel[j]].wlen
				new_group = append(new_group, reg_roms[sel[j]])
			}
			if get_reverse_group(reg_cfg, new_group) {
				rev_str := func(s string) string {
					runes := []rune(s)
					for i, j := 0, len(runes)-1; i < j; i, j = i+1, j-1 {
						runes[i], runes[j] = runes[j], runes[i]
					}
					return string(runes)
				}
				rev := make([]MameROM, 0, len(new_group))
				//for j:=len(new_group)-1; j>=0; j-- {
				for j := 0; j < len(new_group); j++ {
					new_group[j].mapstr = rev_str(new_group[j].mapstr)
					rev = append(rev, new_group[j])
				}
				new_group = rev
			}
			interleave_group(reg,
				new_group, reg_cfg, p,
				machine, cfg, pos, start_pos)
			// Update used bytes
			for j := 0; j < len(sel); j++ {
				reg_roms[sel[j]].used += group_size * reg_roms[sel[j]].wlen
			}
			rom_offset = *pos - old_pos
			if cfg.verbose {
				fmt.Printf("-------------------> %X (pos=%0X)\n", rom_offset, *pos)
			}
		}
	} else {
		// If no_offset is set, then assume all are grouped together and the word length is 1 byte
		if (len(reg_roms) % (reg_cfg.Width / 8)) != 0 {
			return fmt.Errorf("The number of ROMs for the %d-bit region (%s) is not even in %s",
				reg_cfg.Width, reg_cfg.Name, machine.Name)
		}
		assign_1byte_length_as_single_group(reg_roms)
		interleave_group(reg,
			reg_roms, reg_cfg, p,
			machine, cfg, pos, start_pos)
	}
	if cfg.verbose {
		fmt.Println("*******************")
	}
	return nil
}

func assign_1byte_length_as_single_group(reg_roms []MameROM) {
	for j, _ := range reg_roms {
		reg_roms[j].group = 1
		reg_roms[j].wlen = 1
	}
}

func interleave_group(reg string,
	reg_roms []MameROM, reg_cfg *RegCfg, p *XMLNode,
	machine *MachineXML, cfg Mame2MRA, pos *int, start_pos int) {
	reg_pos := 0
	n := p
	deficit := 0
	fill := reg_cfg.fillByte()

	for k := 0; k < len(reg_roms); {
		r := reg_roms[k]
		mapstr := ""
		rom_cnt := len(reg_roms)
		if r.group != 0 {
			// make interleave node at the expected position
			if deficit > 0 {
				fill_upto(pos, *pos+deficit, p, fill)
			}
			reg_pos = *pos - start_pos
			offset := r.Offset
			if reg_cfg.No_offset {
				offset = r.split_offset
			}
			// p.AddNode(fmt.Sprintf("Fill offset at reg_pos=%X",reg_pos) ).comment=true
			fill_upto(pos, ((offset&-2)-reg_pos)+*pos, p, fill)
			deficit = 0
			n = p.AddNode("interleave").AddAttr("output", fmt.Sprintf("%d", reg_cfg.Width))
			if cfg.verbose {
				fmt.Printf("Made %d-bit interleave for %s\n", reg_cfg.Width, reg_cfg.Name)
			}
			// Prepare the map
			for j := r.wlen; j > 0; j-- {
				mapstr = mapstr + strconv.Itoa(j)
			}
			for j := r.wlen; j < (reg_cfg.Width >> 3); j++ {
				mapstr = "0" + mapstr
			}
			if reg_cfg.No_offset {
				rom_cnt = (reg_cfg.Width >> 3) / r.wlen
			}
		}
		process_rom := func(j int) {
			r = reg_roms[j]
			if cfg.verbose {
				fmt.Printf("\tparsing %s (%d-byte words - mapstr=%s)\n", r.Name, r.wlen, mapstr)
			}
			m := add_rom(n, r)
			if r.mapstr == "" && mapstr != "" {
				m.AddAttr("map", mapstr)
				mapstr = mapstr[r.wlen:] + mapstr[0:r.wlen] // rotate the active byte
			} else if r.mapstr != "" {
				m.AddAttr("map", r.mapstr)
			}
			chunk_size := r.Size
			if r.clen > 0 {
				chunk_size = r.clen
			}
			*pos += chunk_size
			if chunk_size < r.Size || r.show_len {
				m.AddAttr("length", fmt.Sprintf("0x%X", chunk_size))
				if offset := r.used + r.add_offset; offset > 0 {
					m.AddAttr("offset", fmt.Sprintf("0x%X", offset))
				}
			}
			if reg_cfg.Rom_len > chunk_size {
				deficit += reg_cfg.Rom_len - chunk_size
			}
			reg_pos = *pos - start_pos
			if blank_len := is_blank(reg_pos, reg, machine, cfg); blank_len > 0 {
				fill_upto(pos, *pos+blank_len, p, fill)
				p.AddComment(fmt.Sprintf("Blank ends at 0x%X", *pos))
			}
		}
		if get_reverse_group(reg_cfg, reg_roms[k:k+rom_cnt]) {
			if cfg.verbose {
				fmt.Printf("Got %d ROMs, with rom_cnt=%d, k=%d\n", len(reg_roms), rom_cnt, k)
			}
			for j := k + rom_cnt - 1; j >= k; j-- {
				if reg_roms[j].group == 0 && get_reverse_width(reg_cfg, reg_roms[j].Name, 16) {
					mapstr = "12" // Should this try to contemplate other cases different from 16 bits?
					n = p.AddNode("interleave").AddAttr("output", "16")
				}
				process_rom(j)
			}
		} else {
			for j := k; j < k+rom_cnt; j++ {
				process_rom(j)
			}
		}
		n = p
		k += rom_cnt
	}
}
