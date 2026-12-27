/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"fmt"
	"log"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"jotego/jtframe/betas"
	. "jotego/jtframe/xmlnode"
)

func dump_mra(args *Args, machine *MachineXML, mra_cfg Mame2MRA, mra_xml *XMLNode, parent_names map[string]string) error {
	name := mra_xml.Child("name")
	game_name := strings.ReplaceAll(name.GetText(), ":", "")
	game_name = strings.ReplaceAll(game_name, "/", "-")
	// Create the output directory
	if args.outdir != "." && args.outdir != "" {
		if args.Verbose {
			fmt.Println("Creating folder ", args.outdir)
		}
		err := os.MkdirAll(args.outdir, 0777)
		if err != nil && !os.IsExist(err) {
			return err
		}
	}
	fname, e := make_mra_filename(args, machine, mra_cfg, game_name, parent_names)
	if e != nil {
		return e
	}
	// fmt.Println("Output to ", fname)
	return os.WriteFile(fname, []byte(mra_text(args, machine, mra_xml)), 0666)
}

func mra_text(args *Args, machine *MachineXML, mra_xml *XMLNode) string {
	if args.cur_alt_version != "" {
		name := mra_xml.Child("name")
		title := name.GetText()
		name.SetText(title + " (" + args.cur_alt_version + ")")
		defer name.SetText(title)
	}
	var b strings.Builder
	b.WriteString(mra_disclaimer(machine, args.Year, args.now.Year()))
	b.WriteString(mra_xml.Dump())
	b.WriteString("\n")
	return b.String()
}

func mra_disclaimer(machine *MachineXML, year string, this_year int) string {
	var disc strings.Builder
	disc.WriteString("<!--          FPGA arcade hardware by Jotego\n")
	disc.WriteString(`
              This core is available for hardware compatible with MiST and MiSTer
              Other FPGA systems may be supported by the time you read this.
              This work is not mantained by the MiSTer project. Please contact the
              core author for issues and updates.

              (c) Jose Tejada, `)
	if year == "" {
		disc.WriteString(fmt.Sprintf("%d", this_year))
	} else {
		disc.WriteString(year)
	}
	disc.WriteString(
		`. Please support this research
              Patreon: https://patreon.com/jotego

              The author does not endorse or participate in illegal distribution
              of copyrighted material. This work can be used with compatible
              software. This software can be homebrew projects or legally
              obtained memory dumps of compatible games.

              This file license is GNU GPLv2.
              You can read the whole license file in
              https://opensource.org/licenses/gpl-2.0.php

-->

`)
	return disc.String()
}

func notEmpty(a, b string) string {
	if a != "" {
		return a
	} else {
		return b
	}
}

func slice2csv(ss []string) string {
	csv := ""
	for k, token := range ss {
		if k > 0 {
			csv += ","
		}
		csv += token
	}
	return csv
}

// Do not pass the macros to make_mra, but instead modifiy the configuration
// based on the macros in parse_toml
func make_mra(machine *MachineXML, cfg Mame2MRA, args *Args) (*XMLNode, string, int, error) {
	root := make_root_node(machine, cfg, args.mame_version)
	corename := set_rbfname(root, cfg).GetText()[2:] // corename = RBF, skipping the JT part
	if len(machine.Input.Control) > 0 {
		root.AddNode("joystick", machine.Input.Control[0].Ways)
	}
	root.AddNode("region", guess_world_region(machine.Description))
	// ROM load
	e := make_ROM(root, machine, cfg, args)
	if e != nil {
		return nil, "", 0, e
	}
	e = MakeMRAChecker(root, machine).Check()
	if e != nil {
		return nil, "", 0, e
	}
	// Beta
	if betas.IsBetaFor(corename, "mister") {
		if e = add_beta_keyload(root); e != nil {
			return nil, "", 0, e
		}
	}
	make_cheat_load(root, machine, cfg, args)
	make_nvram(root, machine, cfg, args.Core)
	// coreMOD
	coremod := make_coreMOD(root, machine, cfg)
	// DIP switches
	def_dipsw := make_switches(root, machine, cfg, args)
	// Buttons
	make_buttons(root, machine, cfg, args)
	return root, def_dipsw, coremod, nil
}

func make_root_node(machine *MachineXML, cfg Mame2MRA, mame_version string) *XMLNode {
	root := MakeNode("misterromdescription")
	make_about_node(&root, cfg.Global)
	make_rotation_node(&root, machine.Display)
	root.AddNode("name", mra_name(machine, cfg))
	root.AddNode("setname", machine.Name)
	root.AddNode("mameversion", mra_mame_version(mame_version))
	root.AddNode("year", machine.Year)
	root.AddNode("manufacturer", machine.Manufacturer)
	root.AddNode("players", strconv.Itoa(machine.Input.Players))
	return &root
}

func make_about_node(root *XMLNode, global GlobalCfg) {
	n := root.AddNode("about")
	n.AddAttr("author", notEmpty(slice2csv(global.Author), "jotego"))
	n.AddAttr("webpage", notEmpty(global.Webpage, "https://patreon.com/jotego"))
	n.AddAttr("twitter", notEmpty(global.Twitter, "@topapate"))
	n.AddAttr("source", "https://jotego/jtcores")
}

func make_rotation_node(root *XMLNode, display MameDisplay) {
	n := root.AddNode("rotation")
	switch display.Rotate {
	case 90:
		n.SetText("vertical (cw)")
	case 270:
		n.SetText("vertical (ccw)")
	default:
		n.SetText("horizontal")
	}
}

func add_beta_keyload(root *XMLNode) error {
	md5sum, crcsum, _, e := betas.Key()
	if e != nil {
		return e
	}
	rom := root.AddNode("rom").AddAttr("index", "17")
	// MiSTer makes a mess of md5 calculations, so I am not using that
	rom.AddAttr("zip", "jtbeta.zip").AddAttr("md5", "None").AddAttr("asm_md5", md5sum)
	part := rom.AddNode("part").AddAttr("name", "beta.bin")
	part.AddAttr("crc", crcsum)
	return nil
}

func make_cheat_load(root *XMLNode, machine *MachineXML, cfg Mame2MRA, args *Args) {
	skip := false
	filename := ""
	family_match := false
	for _, each := range cfg.Cheat.Files {
		if each.Machine == "" && each.Setname == "" && !family_match {
			filename = each.AsmFile
			skip = each.Skip
		}
		if each.Match(machine) > 0 {
			filename = each.AsmFile
			skip = each.Skip
			family_match = true
		}
		if each.Setname == machine.Name {
			filename = each.AsmFile
			skip = each.Skip
			break
		}
	}
	if filename == "" {
		filename = args.Core + ".s"
	}
	asmhex := picoasm(filename, args) // the filename is ignored for betas
	if asmhex != nil && len(asmhex) > 0 && !skip {
		root.AddComment("Machine code for the Picoblaze CPU")
		n := root.AddNode("rom").AddAttr("index", "16")
		if args.JTbin {
			n.AddNode("part").SetText(hexdump(asmhex, 32)).SetIndent()
		} else {
			re := regexp.MustCompile("\\..*$")
			basename := filepath.Base(re.ReplaceAllString(filename, ""))
			n.AddAttr("zip", basename+"_cheat.zip").AddAttr("md5", "None")
			n.AddNode("part").AddAttr("name", basename+".bin")
		}
		if !args.SkipPocket {
			args.pck.pico(asmhex)
		}
	}
}

func hexdump(data []byte, cols int) string {
	var bld strings.Builder
	l := len(data)
	bld.Grow(l << 2)
	for k := range l {
		fmtstr := "%02X "
		if (k % cols) == (cols - 1) {
			fmtstr = "%02X\n"
		}
		bld.WriteString(fmt.Sprintf(fmtstr, data[k]))
	}
	return bld.String()
}

func make_buttons(root *XMLNode, machine *MachineXML, cfg Mame2MRA, args *Args) {
	selected := cfg.select_buttons(machine)
	button_def, button_map := "button 1,button 2", ""
	if selected != nil {
		button_def, button_map = selected.Names, selected.Map
		if args.Verbose {
			fmt.Printf("Buttons set to %s for %s\n", button_def, machine.Name)
		}
	}
	// an explicit command line argument will override the values in TOML
	if args.Buttons != "" {
		button_def = args.Buttons
		button_map = ""
	}
	// Generic default value
	if button_def == "" {
		button_def = "Shot,Jump"
	}
	n := root.AddNode("buttons")
	buttons := strings.Split(button_def, ",")
	buttons_str := ""
	count := 0
	for k := 0; k < len(buttons) && k < cfg.Buttons.Core; k++ {
		buttons_str += buttons[k] + ","
		if buttons[k] != "-" {
			count++
			if count > 6 {
				log.Println("Warning: cannot support more than 6 buttons")
				break
			}
		}
	}
	pad := ""
	pad_keys := "ABXYLR"
	for k := 0; k < len(buttons) && k < cfg.Buttons.Core && k < len(pad_keys); k++ {
		if strings.TrimSpace(buttons[k]) != "-" {
			pad += string(pad_keys[k]) + ","
		}
	}
	for k := len(buttons); k < 6 && k < cfg.Buttons.Core; k++ {
		buttons_str += "-,"
	}
	if button_map != "" {
		// MiSTer skips unnamed core inputs; '-' terminates the default list.
		pad = ""
		for k := 0; k < len(button_map) && k < cfg.Buttons.Core && k < 6; k++ {
			if strings.TrimSpace(buttons[k]) == "-" {
				continue
			}
			pad += string(button_map[k]) + ","
		}
	}
	buttons_str += "Start,Coin,Core credits,Test,Service"
	n.AddAttr("names", buttons_str)
	n.AddAttr("default", pad+"Start,Select,L2,R2,L3")
	n.AddIntAttr("count", count)
}
