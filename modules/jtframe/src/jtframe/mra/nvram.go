/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"log"
	"os"
	"path/filepath"

	"jotego/jtframe/common"
	. "jotego/jtframe/xmlnode"
)

func make_nvram(root *XMLNode, machine *MachineXML, cfg Mame2MRA, corename string) {
	if cfg.ROM.Nvram.length == 0 {
		return
	}
	add_nvram := cfg.ROM.Nvram.Match(machine) > 0
	size := cfg.ROM.Nvram.length
	sizes := cfg.ROM.Nvram.Sizes
	if index := bestMatch(len(sizes), func(k int) int { return sizes[k].Match(machine) }); index >= 0 && sizes[index].Size > 0 {
		add_nvram, size = true, sizes[index].Size
	}
	if rawbytes, e := nvram_file(machine, corename); e == nil { // look in cfg folder for matching file
		rawbytes = nvram_fit(rawbytes, machine, cfg)
		root.AddNode("rom").AddAttr("index", "2").AddNode("part").SetText("\n" + hexdump(rawbytes, 16))
	} else if !nvram_verbatim(root, machine, cfg) { // explicit defaults in the TOML
		nvram_rom(root, machine, cfg) // get the defaults from MAME
	}
	if add_nvram {
		n := root.AddNode("nvram").AddAttr("index", "2")
		n.AddIntAttr("size", size)
	}
}

// nvram_fit cuts defaults longer than JTFRAME_IOCTL_RD, which the release
// core would otherwise receive past the end of its NVRAM
func nvram_fit(rawbytes []byte, machine *MachineXML, cfg Mame2MRA) []byte {
	if len(rawbytes) <= cfg.ROM.Nvram.length {
		return rawbytes
	}
	log.Printf("Warning: NVRAM default for %s has %d bytes but JTFRAME_IOCTL_RD is %d. Truncating it\n",
		machine.Name, len(rawbytes), cfg.ROM.Nvram.length)
	return rawbytes[:cfg.ROM.Nvram.length]
}

func nvram_file(machine *MachineXML, core string) ([]byte, error) {
	cfgdir := common.ConfigFilePath(core, "")
	fname := filepath.Join(cfgdir, machine.Name+".nvm")
	f, e := os.Open(fname)
	if e != nil {
		f.Close()
		if machine.Cloneof == "" {
			return nil, e
		}
		fname := filepath.Join(cfgdir, machine.Cloneof+".nvm")
		f, e = os.Open(fname)
		if e != nil {
			f.Close()
			return nil, e // not found
		}
	}
	f.Close()
	return os.ReadFile(fname)
}

func nvram_default(machine *MachineXML, cfg Mame2MRA) *RawData {
	defaults := cfg.ROM.Nvram.Defaults
	k := bestMatch(len(defaults), func(k int) int {
		if defaults[k].Data == "" {
			return 0
		}
		return defaults[k].Match(machine)
	})
	if k < 0 {
		return nil
	}
	return &defaults[k]
}

func nvram_bytes(machine *MachineXML, cfg Mame2MRA) []byte {
	raw := nvram_default(machine, cfg)
	if raw == nil {
		return nil
	}
	rawbytes := rawdata2bytes(raw.Data)
	for _, each := range cfg.ROM.Nvram.Patches {
		if each.Match(machine) == 0 {
			continue
		}
		patch := rawdata2bytes(each.Data)
		if each.Offset < 0 || each.Offset+len(patch) > len(rawbytes) {
			log.Printf("Warning: NVRAM patch at 0x%X for %s exceeds the default data\n", each.Offset, machine.Name)
			continue
		}
		copy(rawbytes[each.Offset:], patch)
	}
	return rawbytes
}

// NvramData returns the default NVRAM contents given in the TOML for a machine,
// or nil when there are none
func NvramData(machine *MachineXML, cfg Mame2MRA) []byte {
	return nvram_bytes(machine, cfg)
}

func nvram_verbatim(root *XMLNode, machine *MachineXML, cfg Mame2MRA) bool {
	rawbytes := nvram_bytes(machine, cfg)
	if rawbytes != nil {
		rawbytes = nvram_fit(rawbytes, machine, cfg)
		root.AddNode("rom").AddAttr("index", "2").AddNode("part").SetText("\n" + hexdump(rawbytes, 16))
		return true
	}
	return false
}

func nvram_rom(root *XMLNode, machine *MachineXML, cfg Mame2MRA) {
	reg := find_region_cfg(machine, "nvram", cfg)
	if reg == nil {
		return
	}
	roms, e := reg.extract_region(machine.Rom, cfg.ROM.Remove)
	if e != nil {
		log.Printf("Warning: cannot parse NVRAM region in %s: %v\n", machine.Name, e)
		return
	}
	if len(roms) == 0 {
		return
	}
	if len(roms) != 1 {
		log.Printf("Warning: more than one ROM for NVRAM section in %s. Skipping it\n", machine.Name)
		return
	}
	zip_name := make_zip_name(machine, cfg.Global.Zip.Alt)
	rom := root.AddNode("rom").AddAttr("index", "2").AddAttr("zip", zip_name)
	p := rom.AddNode("part")
	p.AddAttr("name", roms[0].Name)
	p.AddAttr("crc", roms[0].Crc)
}
