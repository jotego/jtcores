/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
)

func (args *Args) dump_setnames(parsed_machines []ParsedMachine, parent_names map[string]string) (all_errors error) {
	count := 0
	for _, d := range parsed_machines {
		_, good := parent_names[d.machine.Cloneof]
		if args.is_skippable_setname(d.machine.Name) {
			continue
		}
		if good || len(d.machine.Cloneof) == 0 {
			count++
			if d.err != nil {
				all_errors = common.JoinErrors(all_errors, fmt.Errorf("%s: %w", d.machine.Name, d.err))
				continue
			}
			bad_macros := d.validate_core_macros()
			all_errors = common.JoinErrors(all_errors, bad_macros)
			if slices.ContainsFunc(args.mra_cfg.ROM.Patches, func(patch ROMPatch) bool {
				return patch.shared && patch.Match(d.machine) != 0
			}) {
				args.replace_patches(d)
			}
			if args.PrintNames {
				fmt.Println(d.machine.Description)
			}
			if !args.SkipMRA || !args.SkipPocket {
				all_errors = common.JoinErrors(all_errors, args.dump_alt_versions(d, parent_names))
			}
			if !args.SkipMRA {
				if _, e := args.produce_mra_rom_nvram(d, parent_names, args.mra_cfg); e != nil {
					return common.JoinErrors(all_errors, e)
				}
				args.main_copied = args.main_copied || is_main(d.machine, args.mra_cfg)
			}
			if !args.SkipPocket {
				all_errors = common.JoinErrors(all_errors, args.with_pocket_macros(func() error {
					return args.pck.add(d.machine, args.mra_cfg, args, d.def_dipsw, d.coremod, d.mra_xml, find_md5(d.mra_xml, "0"))
				}))
			}
		} else {
			fmt.Printf("Skipping derivative '%s' as parent '%s' was not found\n",
				d.machine.Name, d.machine.Cloneof)
		}
	}
	if count == 0 {
		all_errors = common.JoinErrors(all_errors, fmt.Errorf("Error: no setnames dumped."))
	}
	return all_errors
}

func (args *Args) dump_alt_versions(d ParsedMachine, parent_names map[string]string) error {
	var all_errors error
	for _, altversion := range collect_alt_versions(d.machine, args.mra_cfg) {
		setname := patch_variant_setname(d.machine.Name, altversion)
		if args.stale_patch_mras[setname] {
			continue
		}
		alt_args := *args
		alt_args.cur_alt_version = altversion
		source := args.mra_cfg.patch_variant(altversion)
		alt_args.SkipPocket = alt_args.SkipPocket || source.Mister_only
		variant := d
		variant.mra_xml = d.mra_xml.Clone()
		variant.mra_xml.Child("setname").SetText(setname)
		rom := rom_by_index(variant.mra_xml, "0")
		if args.mra_cfg.has_variant_regions(d.machine.Name, altversion) {
			if rom == nil {
				all_errors = common.JoinErrors(all_errors, fmt.Errorf("%s (%s) cannot add regions without ROM 0", d.machine.Name, altversion))
				args.stale_patch_mras[setname] = true
				continue
			}
			for _, child := range rom.GetChildren() {
				rom.RmNode(child)
			}
			if e := make_rom_parts(rom, d.machine, args.mra_cfg, &alt_args); e != nil {
				all_errors = common.JoinErrors(all_errors, fmt.Errorf("%s (%s): %w", d.machine.Name, altversion, e))
				args.stale_patch_mras[setname] = true
				continue
			}
		} else {
			alt_args.replace_patches(variant)
		}
		if rom != nil {
			source.configure_variant(variant.mra_xml, rom)
		}
		rom_md5, e := alt_args.produce_mra_rom_nvram(variant, parent_names, args.mra_cfg)
		if e != nil {
			return common.JoinErrors(all_errors, e)
		}
		if !alt_args.SkipPocket {
			all_errors = common.JoinErrors(all_errors, args.with_pocket_macros(func() error {
				return args.pck.add(d.machine, args.mra_cfg, &alt_args, d.def_dipsw, d.coremod, variant.mra_xml, rom_md5)
			}))
		}
	}
	return all_errors
}

// Update the original patch nodes after generated assets have been loaded.
func (args *Args) replace_patches(d ParsedMachine) {
	rom := rom_by_index(d.mra_xml, "0")
	if rom == nil {
		return
	}
	for _, child := range slices.Clone(rom.GetChildren()) {
		if child.GetName() == "patch" {
			rom.RmNode(child)
		}
	}
	make_patches(rom, d.machine, args.mra_cfg, args)
}

func (cfg Mame2MRA) has_variant_regions(setname, altversion string) bool {
	for key := range cfg.ROM.region_data {
		if key.setname == setname && key.altversion == altversion {
			return true
		}
	}
	return false
}

func collect_alt_versions(machine *MachineXML, cfg Mame2MRA) []string {
	all_versions := make([]string, 0, 8)
	for _, each := range cfg.ROM.Patches {
		if each.Altversion == "" || each.Match(machine) == 0 || slices.Contains(all_versions, each.Altversion) {
			continue
		}
		all_versions = append(all_versions, each.Altversion)
	}
	var region_only []string
	for key := range cfg.ROM.region_data {
		if key.setname == machine.Name && key.altversion != "" && !slices.Contains(all_versions, key.altversion) &&
			!slices.Contains(region_only, key.altversion) {
			region_only = append(region_only, key.altversion)
		}
	}
	slices.Sort(region_only)
	return append(all_versions, region_only...)
}

func (args *Args) is_skippable_setname(name string) bool {
	if args.Setname == "" {
		return false
	}
	return args.Setname != name
}

func (args *Args) collect_machines() (machines []ParsedMachine, parent_names map[string]string, e error) {
	parent_names = make(map[string]string)
	machine_pos := make(map[string]int, 256)
	xml_paths := collect_xml_paths(args.Xml_path)
	for _, xml_path := range xml_paths {
		if args.Verbose {
			fmt.Println("Loading XML:", xml_path)
		}
		ex, e := NewExtractor(xml_path)
		if e != nil {
			return nil, nil, e
		}
		ex.Version = args.mame_version
		e = args.collect_machines_from_extractor(ex, &machines, parent_names, machine_pos)
		ex.Close()
		if e != nil {
			return nil, nil, e
		}
	}
	return machines, parent_names, nil
}

func (args *Args) collect_machines_from_extractor(ex *Extractor, machines *[]ParsedMachine, parent_names map[string]string, machine_pos map[string]int) error {
	mra_cfg := args.mra_cfg
	for {
		machine, e := ex.Extract(mra_cfg.Parse)
		if e != nil {
			return fmt.Errorf("while reading %s: %w", args.Xml_path, e)
		}
		if machine == nil {
			return nil
		}
		args.mame_version = ex.Version
		calc_DIP_bits(machine, mra_cfg.Dipsw)
		if args.Verbose {
			fmt.Print("#####################\n#####################\nFound", machine.Name)
			if machine.Cloneof != "" {
				fmt.Printf(" (%s)", machine.Cloneof)
			}
			fmt.Println()
		}
		cloneof := false
		if machine.Cloneof != "" {
			cloneof = true
			delete(parent_names, machine.Name)
		} else {
			parent_names[machine.Name] = machine.Description
		}
		if skip_game(machine, mra_cfg, args) {
			continue
		}
		overrule_mame_definitions(machine, mra_cfg.Global.Overrule)
		rom_regions := add_unlisted_regions(machine.Rom, nil)
		rename_rom_regions(mra_cfg.ROM.Regions, machine.Rom, machine)
		mra_xml, def_dipsw, coremod, e := make_mra(machine, mra_cfg, args)
		pm := ParsedMachine{machine, mra_xml, cloneof, def_dipsw, coremod, e, rom_regions}
		if pos, exists := machine_pos[machine.Name]; exists {
			(*machines)[pos] = pm
		} else {
			machine_pos[machine.Name] = len(*machines)
			*machines = append(*machines, pm)
		}
	}
}

func collect_xml_paths(xml_path string) []string {
	all_paths := []string{xml_path}
	custom_path := filepath.Join(filepath.Dir(xml_path), "custom.xml")
	if custom_path != xml_path && common.FileExists(custom_path) {
		all_paths = append(all_paths, custom_path)
	}
	return all_paths
}

func overrule_mame_definitions(machine *MachineXML, all_rules []Overrule_t) {
	for _, overrule := range all_rules {
		if overrule.Match(machine) > 0 {
			if overrule.Rotate != 0 {
				machine.Display.Rotate = overrule.Rotate
			}
		}
	}
}

func rename_rom_regions(all_cfgs []RegCfg, all_mameroms []MameROM, machine Matcher) {
	for _, regcfg := range all_cfgs {
		if regcfg.Rename == "" || !machine.IsMatch(regcfg) {
			continue
		}
		for k, r := range all_mameroms {
			is_to_be_renamed := r.Region == regcfg.Name
			if is_to_be_renamed {
				all_mameroms[k].Region = regcfg.Rename
			}
		}
	}
}

func (parsed *ParsedMachine) validate_core_macros() error {
	corename := macros.Get("CORENAME")
	context := fmt.Sprintf("Game %s (in %s)", parsed.machine.Name, corename)
	e1 := parsed.validate_vertical(context)
	e2 := parsed.validate_buttons(context)
	e3 := parsed.validate_lightgun(context)
	e4 := parsed.validate_paddle(context)
	return common.JoinErrors(e1, e2, e3, e4)
}

func (parsed *ParsedMachine) validate_vertical(context string) error {
	if parsed.is_vertical() && !macros.IsSet("JTFRAME_VERTICAL") {
		e := fmt.Errorf("%s is vertical but JTFRAME_VERTICAL is not set", context)
		return e
	}
	return nil
}

func (parsed *ParsedMachine) validate_buttons(context string) error {
	if len(parsed.machine.Input.Control) == 0 {
		return nil
	}
	if macros.GetInt("JTFRAME_BUTTONS") < parsed.machine.Input.Control[0].Buttons {
		msg := fmt.Sprintf("%s uses %d buttons but JTFRAME_BUTTONS is set to %d",
			context,
			parsed.machine.Input.Control[0].Buttons,
			macros.GetInt("JTFRAME_BUTTONS"))
		if parsed.machine.Input.Control[0].Buttons <= 6 {
			e := errors.New(msg)
			return e
		} else {
			fmt.Println("Warning:", msg)
		}
	}
	return nil
}

func (parsed *ParsedMachine) is_vertical() bool {
	return parsed.coremod&COREMOD_VERTICAL != 0
}

func (parsed *ParsedMachine) validate_lightgun(context string) error {
	if !macros.IsSet("JTFRAME_LIGHTGUN") && parsed.has_lightgun() {
		e := fmt.Errorf("%s uses a light gun but JTFRAME_LIGHTGUN is not set", context)
		return e
	}
	return nil
}

func (parsed *ParsedMachine) validate_paddle(context string) error {
	if !macros.IsSet("JTFRAME_NOMULTIWAY") && parsed.has_paddle() {
		e := fmt.Errorf("%s uses a paddle but 24-way joystick emulation is enabled. This can create problems. See https://github.com/jotego/jtcores/issues/1001. Set JTFRAME_NOMULTIWAY", context)
		return e
	}
	return nil
}

func (parsed *ParsedMachine) has_lightgun() bool {
	return parsed.coremod&COREMOD_LIGHTGUN != 0
}

func (parsed *ParsedMachine) has_paddle() bool {
	return parsed.machine.Dial() || parsed.machine.HasPaddle()
}

// produce_mra_rom_nvram writes the MRA files and, when requested, the .rom
// file. A set whose ROM cannot be built gets an error message, no .rom file
// and no asm_md5, but it does not stop the other sets or change the exit status
// An invalid ROM path stops the core, as no set can be built
func (args *Args) check_rom_path() error {
	save_rom := !args.SkipMRA && !args.SkipROM
	if (save_rom || args.Md5) && !common.FileExists(args.Rom_path) {
		return fmt.Errorf("ROM path %s is invalid. Provide a valid path to zip files in MAME format\nor call jtframe mra skipping .rom file generation", args.Rom_path)
	}
	return nil
}

func (args *Args) produce_mra_rom_nvram(d ParsedMachine, parent_names map[string]string, mra_cfg Mame2MRA) (rom_md5 string, e error) {
	save_rom := !args.SkipMRA && !args.SkipROM
	if save_rom || args.Md5 {
		var rom_err error
		rom_md5, rom_err = args.roms.convert_rom(d.mra_xml, save_rom, args.cur_alt_version != "" && !args.SkipPocket)
		if rom_err != nil {
			fmt.Fprintf(os.Stderr, "Error (%s): %v\n", args.Core, rom_err)
		}
	}
	if !args.SkipMRA {
		if !save_rom { // convert_rom saves it with the .rom file
			save_nvram(d.mra_xml)
		}
		if e = dump_mra(args, d.machine, mra_cfg, d.mra_xml, parent_names); e != nil {
			return "", e
		}
		if e = args.dump_crt_480i_mra(d.machine, mra_cfg, d.mra_xml, d.coremod, parent_names); e != nil {
			return "", e
		}
	}
	return rom_md5, nil
}

func skip_game(machine *MachineXML, mra_cfg Mame2MRA, args *Args) bool {
	if args.MainOnly && machine.Cloneof != "" && !slices.Contains(mra_cfg.Parse.Main_setnames, machine.Name) {
		if args.Verbose {
			fmt.Println("Skipping ", machine.Description, "for it is not the main version of the game")
		}
		return true
	}
	if mra_cfg.Parse.Skip.Bootlegs &&
		strings.Index(
			strings.ToLower(machine.Description), "bootleg") != -1 {
		if args.Verbose {
			fmt.Println("Skipping ", machine.Description, "for it's a bootleg")
		}
		return true
	}
	for _, d := range mra_cfg.Parse.Skip.Descriptions {
		if strings.Index(machine.Description, d) != -1 {
			if args.Verbose {
				fmt.Println("Skipping ", machine.Description, "for its description")
			}
			return true
		}
	}
	if m := mra_cfg.Parse.Skip.Match(machine); m > 1 {
		if args.Verbose {
			fmt.Printf("Skipping %s for level %d matching\n", machine.Description, m)
		}
		return true
	}
	if m := mra_cfg.Parse.Debug.Match(machine); m > 1 && args.Nodbg {
		if args.Verbose {
			fmt.Printf("Skipping %s (debug phase) for level %d matching\n", machine.Description, m)
		}
		return true
	}
	// Parse Must-be conditions
	// Check must-be machine names
	machine_ok := len(mra_cfg.Parse.Mustbe.Machines) == 0
	for _, each := range mra_cfg.Parse.Mustbe.Machines {
		if is_family(each, machine) {
			if args.Verbose {
				fmt.Println("Parsing ", machine.Description, "for matching machine name")
			}
			machine_ok = true
			break
		}
	}
	return !machine_ok
}
