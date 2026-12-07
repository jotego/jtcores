/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"fmt"
	"log"

	. "jotego/jtframe/xmlnode"
)

// make_region_parts checks that the width is 16 or 32
func parse_singleton(reg_roms []MameROM, reg_cfg *RegCfg, p *XMLNode) int {
	pos := 0
	var n *XMLNode
	p.AddComment("Singleton region. The files are merged with themselves.")
	msb := (reg_cfg.Width / 8) - 1
	divider := reg_cfg.Width >> 3
	mapfmt := fmt.Sprintf("%%0%db", divider)
	for _, r := range reg_roms {
		n = p.AddNode("interleave").AddAttr("output", fmt.Sprintf("%d", reg_cfg.Width))
		mapbyte := 1
		if reg_cfg.Reverse {
			mapbyte = 1 << msb // 2 for 16 bits, 8 for 32 bits
		}
		for k := range divider {
			m := add_rom(n, r)
			m.AddAttr("offset", fmt.Sprintf("0x%04x", r.Size/divider*k))
			m.AddAttr("map", fmt.Sprintf(mapfmt, mapbyte))
			m.AddAttr("length", fmt.Sprintf("0x%04X", r.Size/divider))
			// Second half
			if reg_cfg.Reverse {
				mapbyte >>= 1
			} else {
				mapbyte <<= 1
			}
		}
		pos += r.Size
	}
	return pos
}

func parse_straight_dump(split_offset, split_minlen int, reg string, reg_roms []MameROM, reg_cfg *RegCfg, p *XMLNode, machine *MachineXML, cfg Mame2MRA, pos *int) {
	reg_pos := 0
	start_pos := *pos
	fill := reg_cfg.fillByte()
	for _, r := range reg_roms {
		offset := r.Offset
		if reg_cfg.No_offset || ((offset &^ 0xf) == 0) {
			offset = 0
		} else {
			if delta := fill_upto(pos, ((offset&-2)-reg_pos)+*pos, p, fill); delta < 0 {
				log.Printf("Warning: ROM start overcome at 0x%X (expected 0x%X - delta=%X)\n",
					*pos, ((offset&-2)-reg_pos)+*pos, delta)
				log.Printf("\t while parsing region %s (%s)\n", reg_cfg.Name, machine.Name)
			}
		}
		rom_pos := *pos
		// check if the next ROM should be split
		rom_len := 0
		var m, pp *XMLNode
		if get_reverse(reg_cfg, r.Name) {
			pp = p.AddNode("interleave").AddAttr("output", "16")
			m = add_rom(pp, r)
			m.AddAttr("map", "12")
		} else {
			m = add_rom(p, r)
		}
		// Parse ROM splits by marking the dumped ROM above
		// as only the first half, filling in a blank, and
		// adding the second half
		if *pos-start_pos <= split_offset && *pos-start_pos+r.Size > split_offset && split_minlen > (r.Size>>1) {
			if cfg.verbose {
				fmt.Printf("\t-split on single ROM file at %X\n", split_offset)
			}
			rom_len = r.Size >> 1
			m.AddAttr("length", fmt.Sprintf("0x%X", rom_len))
			*pos += rom_len
			fill_upto(pos, *pos+split_minlen-rom_len, p, fill)
			// second half
			if get_reverse(reg_cfg, r.Name) {
				pp := p.AddNode("interleave").AddAttr("output", "16")
				m = add_rom(pp, r)
				m.AddAttr("map", "12")
			} else {
				m = add_rom(p, r)
			}
			m.AddAttr("length", fmt.Sprintf("0x%X", rom_len))
			m.AddAttr("offset", fmt.Sprintf("0x%X", rom_len))
			*pos += rom_len
		} else {
			filled := false
			if reg_cfg.Rom_len != 0 && r.Size != 0 {
				mirror_cnt := reg_cfg.Rom_len / r.Size
				// fill with mirror images of the current file when it makes sense
				// some games expect to have these mirrors either during game play or ROM checks
				// examples in jtshouse core: quester, wldcourt, ws89. See issue #656
				if (mirror_cnt == 2 || mirror_cnt == 4 || mirror_cnt == 8) && reg_cfg.Rom_len%mirror_cnt == 0 {
					filled = true
					for k := 1; k < mirror_cnt; k = k + 1 {
						if pp != nil {
							p.InsertNode(*pp)
						} else {
							p.InsertNode(*m)
						}
						*pos += r.Size
					}
				}
			}
			if reg_cfg.Rom_len != 0 && !filled { // length attribute is sometimes needed because the dump size might be wrong
				m.AddAttr("length", fmt.Sprintf("0x%X", reg_cfg.Rom_len))
			}
			*pos += r.Size
		}
		if reg_cfg.Rom_len > r.Size {
			fill_upto(pos, reg_cfg.Rom_len+rom_pos, p, fill)
		}
		reg_pos = *pos - start_pos
		if blank_len := is_blank(reg_pos, reg, machine, cfg); blank_len > 0 {
			fill_upto(pos, *pos+blank_len, p, fill)
			p.AddComment(fmt.Sprintf("Blank ends at 0x%X", *pos))
		}
		reg_pos = *pos - start_pos
	}
}
