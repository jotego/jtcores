/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"bufio"
	"errors"
	"fmt"
	"log"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strconv"
	"strings"

	"jotego/jtframe/betas"
	"jotego/jtframe/common"
	"jotego/jtframe/macros"
	. "jotego/jtframe/xmlnode"
)

func (args *Args) Convert() error {
	pocket_clear()
	defer close_allzip()
	parse_args(args)
	e := args.make_macros()
	if e != nil {
		return e
	}
	args.mra_cfg, e = ParseTomlFile(args.Core)
	if e != nil {
		return fmt.Errorf("while parsing TOML file: %w", e)
	}
	args.mra_cfg.rbf = "jt" + args.Core
	// Set the platform name if blank
	if args.mra_cfg.Global.Platform == "" {
		args.mra_cfg.Global.Platform = "jt" + args.Core
	}
	if args.Show_platform {
		fmt.Printf("%s", args.mra_cfg.Global.Platform)
		return nil
	}
	if args.mra_cfg.is_romless() {
		return args.convert_romless()
	}
	if !args.SkipPocket {
		args.with_pocket_macros(func() { pocket_init(args.mra_cfg, *args) })
	}
	parsed_machines, parent_names := collect_machines(args.mra_cfg, *args)
	if len(args.mra_cfg.Parse.Sourcefile) == 0 {
		machine := &args.mra_cfg.Parse.Machine
		parsed := args.make_from_name(machine, args.mra_cfg)
		parsed_machines = append(parsed_machines, parsed)
	}
	patch_errors, e := args.build_patch_sources(parsed_machines)
	if e != nil {
		return e
	}
	// Add explicit parents to the list
	for _, p := range args.mra_cfg.Parse.Parents {
		parent_names[p.Name] = p.Description
	}
	// Dump MRA is delayed for later so we get all the parent names collected
	if Verbose || len(parsed_machines) == 0 {
		log.Println("Total: ", len(parsed_machines), " games")
	}
	args.main_copied = args.SkipMRA
	all_errors := common.JoinErrors(patch_errors, args.dump_setnames(parsed_machines, parent_names))
	if !args.SkipMRA {
		all_errors = common.JoinErrors(all_errors, delete_stale_patch_mras(args.mra_cfg.rbf, args.outdir, args.stale_patch_mras))
	}
	all_errors = common.JoinErrors(all_errors, validate_rom_regions(parsed_machines, args.mra_cfg))
	bad_header := dump_verilog_header(args.Core, args.mra_cfg.Header)
	all_errors = common.JoinErrors(all_errors, bad_header)
	if !args.main_copied {
		log.Printf("Warning (%s): No single MRA was highlighted as the main one.\nSet it in the TOML file parse.main_setnames key\n", args.Core)
	}
	if !args.SkipPocket {
		args.with_pocket_macros(pocket_save)
	}
	return all_errors
}

// make_macros leaves the MiSTer macros active and keeps the Pocket ones,
// unless the core skips the Pocket. MRA files go with release cores: debug
// lines in macros.def do not apply
func (args *Args) make_macros() error {
	if !args.SkipPocket {
		macros.MakeMacros(args.Core, pocket_target, macros.JTFRAME_RELEASE)
		if e := macros.CheckMacros(); e != nil {
			return fmt.Errorf("%s target: %w", pocket_target, e)
		}
		args.SkipPocket = macros.IsSet("JTFRAME_SKIP")
		args.pocket_macros = macros.Backup()
	}
	macros.MakeMacros(args.Core, mra_target, macros.JTFRAME_RELEASE)
	args.mra_macros = macros.Backup()
	return macros.CheckMacros()
}

// with_pocket_macros runs f with the Pocket macros active
func (args *Args) with_pocket_macros(f func()) {
	args.pocket_macros()
	defer args.mra_macros()
	f()
}

func (args *Args) convert_romless() error {
	if args.Setname != "" {
		return fmt.Errorf("ROM-less MRA generation does not support --setname")
	}
	if args.SkipMRA {
		return nil
	}
	machine := &MachineXML{
		Name:         args.Core,
		Description:  romless_mra_name(args.mra_cfg, args.Core),
		Year:         "",
		Manufacturer: "Jotego",
	}
	root := make_romless_mra(machine, args.mra_cfg, *args)
	dump_mra(*args, machine, args.mra_cfg, root, nil)
	return dump_verilog_header(args.Core, args.mra_cfg.Header)
}

func (cfg Mame2MRA) is_romless() bool {
	return len(cfg.Parse.Sourcefile) == 0 &&
		cfg.Parse.Machine.Name == "" &&
		len(cfg.ROM.Regions) == 0
}

func romless_mra_name(cfg Mame2MRA, corename string) string {
	if cfg.Global.Platform != "" {
		return cfg.Global.Platform
	}
	return "jt" + corename
}

func make_romless_mra(machine *MachineXML, cfg Mame2MRA, args Args) *XMLNode {
	root := MakeNode("misterromdescription")
	make_about_node(&root, cfg.Global)
	root.AddNode("name", machine.Description)
	root.AddNode("setname", machine.Name)
	set_rbfname(&root, machine, cfg, args)
	return &root
}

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
			if args.PrintNames {
				fmt.Println(d.machine.Description)
			}
			if !args.SkipMRA || !args.SkipPocket {
				all_errors = common.JoinErrors(all_errors, args.dump_alt_versions(d, parent_names))
			}
			if !args.SkipMRA {
				args.produce_mra_rom_nvram(d, parent_names, args.mra_cfg)
				args.main_copied = args.main_copied || is_main(d.machine, args.mra_cfg)
			}
			if !args.SkipPocket {
				args.with_pocket_macros(func() {
					pocket_add(d.machine, args.mra_cfg, *args, d.def_dipsw, d.coremod, d.mra_xml, find_md5(d.mra_xml, "0"))
				})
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
		variant.mra_xml.GetNode("setname").SetText(setname)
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
			if e := make_rom_parts(rom, d.machine, args.mra_cfg, alt_args); e != nil {
				all_errors = common.JoinErrors(all_errors, fmt.Errorf("%s (%s): %w", d.machine.Name, altversion, e))
				args.stale_patch_mras[setname] = true
				continue
			}
		} else if rom != nil {
			for _, child := range rom.GetChildren() {
				if child.GetName() == "patch" {
					rom.RmNode(child)
				}
			}
			make_patches(rom, d.machine, args.mra_cfg, alt_args)
		}
		if rom != nil {
			source.configure_variant(variant.mra_xml, rom)
		}
		rom_md5 := alt_args.produce_mra_rom_nvram(variant, parent_names, args.mra_cfg)
		if !alt_args.SkipPocket {
			args.with_pocket_macros(func() {
				pocket_add(d.machine, args.mra_cfg, alt_args, d.def_dipsw, d.coremod, variant.mra_xml, rom_md5)
			})
		}
	}
	return all_errors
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

func collect_machines(mra_cfg Mame2MRA, args Args) (machines []ParsedMachine, parent_names map[string]string) {
	parent_names = make(map[string]string)
	machine_pos := make(map[string]int, 256)
	xml_paths := collect_xml_paths(args.Xml_path)
	for _, xml_path := range xml_paths {
		if Verbose {
			fmt.Println("Loading XML:", xml_path)
		}
		ex := NewExtractor(xml_path)
		collect_machines_from_extractor(ex, mra_cfg, args, &machines, parent_names, machine_pos)
		ex.Close()
	}
	return machines, parent_names
}

func collect_machines_from_extractor(ex *Extractor, mra_cfg Mame2MRA, args Args, machines *[]ParsedMachine, parent_names map[string]string, machine_pos map[string]int) {
	for {
		machine := ex.Extract(mra_cfg.Parse)
		if machine == nil {
			break
		}
		calc_DIP_bits(machine, mra_cfg.Dipsw)
		if Verbose {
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

func (args *Args) make_from_name(machine *MachineXML, mra_cfg Mame2MRA) ParsedMachine {
	if machine.Name == "" {
		return ParsedMachine{machine: machine, err: fmt.Errorf("neither sourcefile nor explicit machine definitions in the [parse] section")}
	}
	mra_xml, def_dipsw, coremod, e := make_mra(machine, mra_cfg, *args)
	return ParsedMachine{
		machine:     machine,
		mra_xml:     mra_xml,
		def_dipsw:   def_dipsw,
		coremod:     coremod,
		err:         e,
		rom_regions: add_unlisted_regions(machine.Rom, nil),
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
func (args *Args) produce_mra_rom_nvram(d ParsedMachine, parent_names map[string]string, mra_cfg Mame2MRA) (rom_md5 string) {
	save_rom := !args.SkipMRA && !args.SkipROM
	if save_rom || args.Md5 {
		if !common.FileExists(args.Rom_path) {
			fmt.Printf("ROM path %s is invalid. Provide a valid path to zip files in MAME format\nor call jtframe mra skipping .rom file generation.\n", args.Rom_path)
			os.Exit(1)
		}
		var e error
		rom_md5, e = convert_rom(d.mra_xml, save_rom, args.Rom_path, args.cur_alt_version != "" && !args.SkipPocket)
		if e != nil {
			fmt.Fprintf(os.Stderr, "Error (%s): %v\n", args.Core, e)
		}
	}
	if !args.SkipMRA {
		if !save_rom { // convert_rom saves it with the .rom file
			save_nvram(d.mra_xml)
		}
		dump_mra(*args, d.machine, mra_cfg, d.mra_xml, parent_names)
		args.dump_crt_480i_mra(d.machine, mra_cfg, d.mra_xml, d.coremod, parent_names)
	}
	return rom_md5
}

func skip_game(machine *MachineXML, mra_cfg Mame2MRA, args Args) bool {
	if args.MainOnly && machine.Cloneof != "" && !slices.Contains(mra_cfg.Parse.Main_setnames, machine.Name) {
		if Verbose {
			fmt.Println("Skipping ", machine.Description, "for it is not the main version of the game")
		}
		return true
	}
	if mra_cfg.Parse.Skip.Bootlegs &&
		strings.Index(
			strings.ToLower(machine.Description), "bootleg") != -1 {
		if Verbose {
			fmt.Println("Skipping ", machine.Description, "for it's a bootleg")
		}
		return true
	}
	for _, d := range mra_cfg.Parse.Skip.Descriptions {
		if strings.Index(machine.Description, d) != -1 {
			if Verbose {
				fmt.Println("Skipping ", machine.Description, "for its description")
			}
			return true
		}
	}
	if m := mra_cfg.Parse.Skip.Match(machine); m > 1 {
		if Verbose {
			fmt.Printf("Skipping %s for level %d matching\n", machine.Description, m)
		}
		return true
	}
	if m := mra_cfg.Parse.Debug.Match(machine); m > 1 && args.Nodbg {
		if Verbose {
			fmt.Printf("Skipping %s (debug phase) for level %d matching\n", machine.Description, m)
		}
		return true
	}
	// Parse Must-be conditions
	// Check must-be machine names
	machine_ok := len(mra_cfg.Parse.Mustbe.Machines) == 0
	for _, each := range mra_cfg.Parse.Mustbe.Machines {
		if is_family(each, machine) {
			if Verbose {
				fmt.Println("Parsing ", machine.Description, "for matching machine name")
			}
			machine_ok = true
			break
		}
	}
	return !machine_ok
}

func rm_spsp(a string) string {
	re := regexp.MustCompile(" +")
	return re.ReplaceAllString(a, " ") // Remove duplicated spaces
}

// //////////////////////////////////////////////////////////////////////
func fix_filename(filename string) string {
	x := strings.ReplaceAll(filename, "World?", "World")
	x = rm_spsp(x)
	return strings.ReplaceAll(x, "?", "x")
}

func is_main(machine *MachineXML, mra_cfg Mame2MRA) bool {
	if machine.Cloneof == "" {
		return true
	}
	return slices.Contains(mra_cfg.Parse.Main_setnames, machine.Name)
}

func dump_mra(args Args, machine *MachineXML, mra_cfg Mame2MRA, mra_xml *XMLNode, parent_names map[string]string) {
	name := mra_xml.GetNode("name")
	game_name := strings.ReplaceAll(name.GetText(), ":", "")
	game_name = strings.ReplaceAll(game_name, "/", "-")
	// Create the output directory
	if args.outdir != "." && args.outdir != "" {
		if Verbose {
			fmt.Println("Creating folder ", args.outdir)
		}
		err := os.MkdirAll(args.outdir, 0777)
		if err != nil && !os.IsExist(err) {
			log.Fatal(err, args.outdir)
		}
	}
	fname := make_mra_filename(args, machine, mra_cfg, game_name, parent_names)
	if args.cur_alt_version != "" {
		title := name.GetText()
		name.SetText(title + " (" + args.cur_alt_version + ")")
		defer name.SetText(title)
	}
	// fmt.Println("Output to ", fname)
	var b strings.Builder
	b.WriteString(mra_disclaimer(machine, args.Year))
	b.WriteString(mra_xml.Dump())
	b.WriteString("\n")
	os.WriteFile(fname, []byte(b.String()), 0666)
}

func make_mra_filename(args Args, machine *MachineXML, mra_cfg Mame2MRA, game_name string, parent_names map[string]string) string {
	if args.cur_alt_version != "" {
		alt_parent_dir := get_alt_patch_dir(args, machine, mra_cfg, parent_names)
		err := os.MkdirAll(alt_parent_dir, 0775)
		if err != nil && !os.IsExist(err) {
			log.Fatal(err, alt_parent_dir)
		}
		if mra_cfg.patch_variant(args.cur_alt_version).Altversion != "" {
			return filepath.Join(alt_parent_dir, fmt.Sprintf("%s (%s).mra", fix_filename(game_name), args.cur_alt_version))
		}
		return filepath.Join(alt_parent_dir, fmt.Sprintf("(%s)%s.mra", args.cur_alt_version, fix_filename(game_name)))
	}
	alt_parent_dir := get_alt_parent_dir(args, machine, mra_cfg, parent_names)
	fname := args.outdir
	if alt_parent_dir != args.altdir {
		fname = alt_parent_dir
		err := os.MkdirAll(fname, 0775)
		if err != nil && !os.IsExist(err) {
			log.Fatal(err, fname)
		}
	}
	return fname + "/" + fix_filename(game_name) + ".mra"
}

func get_alt_patch_dir(args Args, machine *MachineXML, mra_cfg Mame2MRA, parent_names map[string]string) string {
	parent_dir := get_alt_parent_dir(args, machine, mra_cfg, parent_names)
	if parent_dir != args.altdir {
		return parent_dir
	}
	group_name := get_altdir_name(machine.Description)
	return filepath.Join(args.altdir, "_"+group_name)
}

func get_alt_parent_dir(args Args, machine *MachineXML, mra_cfg Mame2MRA, parent_names map[string]string) string {
	main_mra := is_main(machine, mra_cfg)
	if machine.Cloneof == "" || main_mra {
		return args.altdir
	}
	parent_name := parent_names[machine.Cloneof]
	group_name := get_altdir_name(parent_name)
	return filepath.Join(args.altdir, "_"+group_name)
}

func get_altdir_name(parent_name string) string {
	pure_name := strings.ReplaceAll(parent_name, ":", "")
	if k := strings.Index(pure_name, "("); k != -1 {
		pure_name = pure_name[0:k]
	}
	if k := strings.Index(pure_name, " - "); k != -1 {
		left := pure_name[0:k]
		right := pure_name[k+3:]
		if prefer_right_half(right) {
			pure_name = right
		} else {
			pure_name = left
		}
	}
	pure_name = strings.ReplaceAll(pure_name, "/", "") // Prevent the creation of folders!
	pure_name = strings.TrimSpace(pure_name)
	pure_name = rm_spsp(pure_name)
	return pure_name
}

func prefer_right_half(right string) bool {
	return strings.HasPrefix(right, "Turtles in Time")
}

func mra_disclaimer(machine *MachineXML, year string) string {
	var disc strings.Builder
	disc.WriteString("<!--          FPGA arcade hardware by Jotego\n")
	disc.WriteString(`
              This core is available for hardware compatible with MiST and MiSTer
              Other FPGA systems may be supported by the time you read this.
              This work is not mantained by the MiSTer project. Please contact the
              core author for issues and updates.

              (c) Jose Tejada, `)
	if year == "" {
		disc.WriteString(fmt.Sprintf("%d", common.Now().Year()))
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

func guess_world_region(name string) string {
	p0 := strings.Index(name, "(")
	if p0 < 0 {
		return "World"
	}
	name = name[p0+1:]
	p1 := strings.Index(name, ")")
	if p1 < 0 {
		return "World"
	}
	name = strings.ToLower(name[:p1])
	regions := []struct{ key, region string }{
		{"world", "World"}, {"japan", "Japan"}, {"euro", "Europe"}, {"asia", "Asia"},
		{"korea", "Korea"}, {"taiwan", "Taiwan"}, {"hispanic", "Hispanic"}, {"brazil", "Brazil"},
	}
	for _, each := range regions {
		if strings.Contains(name, each.key) {
			return each.region
		}
	}
	return "World"
}

func set_rbfname(root *XMLNode, machine *MachineXML, cfg Mame2MRA, args Args) *XMLNode {
	return root.AddNode("rbf", cfg.rbf)
}

func mra_name(machine *MachineXML, cfg Mame2MRA) string {
	for _, ren := range cfg.Parse.Rename {
		if ren.Setname == machine.Name {
			return ren.Name
		}
	}
	return machine.Description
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
func make_mra(machine *MachineXML, cfg Mame2MRA, args Args) (*XMLNode, string, int, error) {
	root := make_root_node(machine, cfg)
	corename := set_rbfname(root, machine, cfg, args).GetText()[2:] // corename = RBF, skipping the JT part
	if len(machine.Input.Control) > 0 {
		root.AddNode("joystick", machine.Input.Control[0].Ways)
	}
	root.AddNode("region", guess_world_region(machine.Description))
	// Custom tags, sort them first
	info := append(cfg.Global.Info, args.Info...)
	sort.Slice(info, func(p, q int) bool {
		return info[p].Tag[0] < info[q].Tag[0]
	})
	for _, t := range info {
		root.AddNode(t.Tag, t.Value)
	}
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
	if !cfg.Cheat.Disable {
		make_cheat_load(root, machine, cfg, args)
	}
	make_nvram(root, machine, cfg, args.Core)
	// coreMOD
	coremod := make_coreMOD(root, machine, cfg)
	// DIP switches
	def_dipsw := make_switches(root, machine, cfg, args)
	// Buttons
	make_buttons(root, machine, cfg, args)
	return root, def_dipsw, coremod, nil
}

func make_root_node(machine *MachineXML, cfg Mame2MRA) *XMLNode {
	root := MakeNode("misterromdescription")
	make_about_node(&root, cfg.Global)
	make_rotation_node(&root, machine.Display)
	root.AddNode("name", mra_name(machine, cfg))
	root.AddNode("setname", machine.Name)
	root.AddNode("mameversion", Mame_version())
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

func make_cheat_load(root *XMLNode, machine *MachineXML, cfg Mame2MRA, args Args) {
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
	asmhex := picoasm(filename, cfg, args) // the filename is ignored for betas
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
			pocket_pico(asmhex)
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

func make_buttons(root *XMLNode, machine *MachineXML, cfg Mame2MRA, args Args) {
	selected := cfg.select_buttons(machine)
	button_def, button_map := "button 1,button 2", ""
	if selected != nil {
		button_def, button_map = selected.Names, selected.Map
		if Verbose {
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

func make_devROM(root *XMLNode, machine *MachineXML, cfg Mame2MRA, pos *int) {
	for _, dev := range machine.Devices {
		if strings.Contains(dev.Name, "fd1089") {
			reg_cfg := find_region_cfg(machine, "fd1089", cfg)
			if delta := fill_upto(pos, reg_cfg.start, root); delta < 0 {
				fmt.Printf(
					"\tstart offset overcome by 0x%X while adding FD1089 LUT\n", -delta)
			}
			root.AddComment(fmt.Sprintf(
				"FD1089 base table starts at 0x%X", *pos))
			root.AddNode("part").SetText(hexdump(fd1089_bin[:], 16)).SetIndent()
			*pos += len(fd1089_bin)
		}
	}
}

// if the region is marked for splitting returns the
// offset at which it must occur. Otherwise, zero
// only one split per region will be applied
func is_split(reg string, machine *MachineXML, cfg Mame2MRA) (offset, min_len int) {
	offset = 0
	min_len = 0
	for _, split := range cfg.ROM.Splits {
		if (split.Region != "" && split.Region != reg) ||
			split.Match(machine) == 0 {
			continue
		}
		offset = split.Offset
		min_len = split.Min_len
	}
	return offset, min_len
}

type flag_info struct {
	pargs *Args
}

func (p *flag_info) String() string {
	s := ""
	if p.pargs != nil {
		for _, i := range p.pargs.Info {
			if len(s) > 0 {
				s += ";"
			}
			s = s + i.Tag + "=" + i.Value
		}
	}
	return s
}

func (p *flag_info) Set(a string) error {
	s := strings.Split(a, "=")
	var i Info
	i.Tag = s[0]
	if len(s) > 1 {
		i.Value = s[1]
	}
	p.pargs.Info = append(p.pargs.Info, i)
	return nil
}

func Replace_Hex(orig string) string {
	scanner := bufio.NewScanner(strings.NewReader(orig))
	var builder strings.Builder
	re := regexp.MustCompile(`0x[0-9a-fA-F]*`)
	for scanner.Scan() {
		t := scanner.Text()
		matches := re.FindAll([]byte(t), -1)
		for _, match := range matches {
			val, _ := strconv.ParseInt(string(match[2:]), 16, 0)
			conv := fmt.Sprintf("%d", val)
			t = strings.Replace(t, string(match), conv, -1)
		}
		builder.WriteString(t + "\n")
	}
	return builder.String()
}

// //////////////// Devices
var fd1089_bin = [256]byte{
	0x00, 0x1c, 0x76, 0x6a, 0x5e, 0x42, 0x24, 0x38, 0x4b, 0x67, 0xad, 0x81,
	0xe9, 0xc5, 0x03, 0x2f, 0x45, 0x69, 0xaf, 0x83, 0xe7, 0xcb, 0x01, 0x2d,
	0x02, 0x1e, 0x78, 0x64, 0x5c, 0x40, 0x2a, 0x36, 0x32, 0x2e, 0x44, 0x58,
	0xe4, 0xf8, 0x9e, 0x82, 0x29, 0x05, 0xcf, 0xe3, 0x93, 0xbf, 0x79, 0x55,
	0x3f, 0x13, 0xd5, 0xf9, 0x85, 0xa9, 0x63, 0x4f, 0xb8, 0xa4, 0xc2, 0xde,
	0x6e, 0x72, 0x18, 0x04, 0x0c, 0x10, 0x7a, 0x66, 0xfc, 0xe0, 0x86, 0x9a,
	0x47, 0x6b, 0xa1, 0x8d, 0xbb, 0x97, 0x51, 0x7d, 0x17, 0x3b, 0xfd, 0xd1,
	0xeb, 0xc7, 0x0d, 0x21, 0xa0, 0xbc, 0xda, 0xc6, 0x50, 0x4c, 0x26, 0x3a,
	0x3e, 0x22, 0x48, 0x54, 0x46, 0x5a, 0x3c, 0x20, 0x25, 0x09, 0xc3, 0xef,
	0xc1, 0xed, 0x2b, 0x07, 0x6d, 0x41, 0x87, 0xab, 0x89, 0xa5, 0x6f, 0x43,
	0x1a, 0x06, 0x60, 0x7c, 0x62, 0x7e, 0x14, 0x08, 0x0a, 0x16, 0x70, 0x6c,
	0xdc, 0xc0, 0xaa, 0xb6, 0x4d, 0x61, 0xa7, 0x8b, 0xf7, 0xdb, 0x11, 0x3d,
	0x5b, 0x77, 0xbd, 0x91, 0xe1, 0xcd, 0x0b, 0x27, 0x80, 0x9c, 0xf6, 0xea,
	0x56, 0x4a, 0x2c, 0x30, 0xb0, 0xac, 0xca, 0xd6, 0xee, 0xf2, 0x98, 0x84,
	0x37, 0x1b, 0xdd, 0xf1, 0x95, 0xb9, 0x73, 0x5f, 0x39, 0x15, 0xdf, 0xf3,
	0x9b, 0xb7, 0x71, 0x5d, 0xb2, 0xae, 0xc4, 0xd8, 0xec, 0xf0, 0x96, 0x8a,
	0xa8, 0xb4, 0xd2, 0xce, 0xd0, 0xcc, 0xa6, 0xba, 0x1f, 0x33, 0xf5, 0xd9,
	0xfb, 0xd7, 0x1d, 0x31, 0x57, 0x7b, 0xb1, 0x9d, 0xb3, 0x9f, 0x59, 0x75,
	0x8c, 0x90, 0xfa, 0xe6, 0xf4, 0xe8, 0x8e, 0x92, 0x12, 0x0e, 0x68, 0x74,
	0xe2, 0xfe, 0x94, 0x88, 0x65, 0x49, 0x8f, 0xa3, 0x99, 0xb5, 0x7f, 0x53,
	0x35, 0x19, 0xd3, 0xff, 0xc9, 0xe5, 0x23, 0x0f, 0xbe, 0xa2, 0xc8, 0xd4,
	0x4e, 0x52, 0x34, 0x28}

////////////////////////////////////
// Command line arguments

func parse_args(args *Args) {
	cores := os.Getenv("CORES")
	if args.Toml_path == "" && args.Core != "" {
		if len(cores) == 0 {
			log.Fatal("JTFILES: environment variable CORES is not defined")
		}
		args.Toml_path = TomlPath(args.Core)
	}
	if Verbose {
		fmt.Println("Parsing ", args.Toml_path)
	}
	release_dir := filepath.Join(os.Getenv("JTROOT"), "release")
	if args.JTbin {
		release_dir = os.Getenv("JTBIN")
		if release_dir == "" {
			log.Fatal("jtframe mra: JTBIN path must be defined")
		}
	}
	args.cheatdir = filepath.Join(release_dir, "games", "mame")
	args.outdir = filepath.Join(release_dir, "mra")
	args.altdir = filepath.Join(args.outdir, "_alternatives")
	args.pocketdir = filepath.Join(release_dir, "pocket", "raw")
	args.firmware_dir = filepath.Join(cores, args.Core, "firmware")
}

func dump_verilog_header(corename string, hdr HeaderCfg) error {
	bb, e := hdr.MakeVerilog(corename)
	if e != nil {
		return e
	}
	if len(bb) == 0 {
		return nil
	}
	fname := "jt" + corename + "_header.v"
	fname = filepath.Join(os.Getenv("CORES"), corename, "hdl", fname)
	return os.WriteFile(fname, bb, 0664)
}
