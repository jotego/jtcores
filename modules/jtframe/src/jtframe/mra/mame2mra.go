/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"fmt"
	"log"
	"os"
	"path/filepath"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
	. "jotego/jtframe/xmlnode"
)

func (args *Args) Convert() error {
	args.mame_version = default_mame_version
	args.pck = &pocket_run{verbose: args.Verbose}
	args.roms = new_rom_builder(args.Rom_path, args.Verbose)
	defer args.roms.close()
	parse_args(args)
	e := args.make_macros()
	if e != nil {
		return e
	}
	if args.now, e = common.Now(); e != nil {
		return e
	}
	args.pck.now = args.now
	args.mra_cfg, e = ParseTomlFile(args.Core)
	if e != nil {
		return fmt.Errorf("while parsing TOML file: %w", e)
	}
	args.mra_cfg.rbf = "jt" + args.Core
	args.mra_cfg.verbose = args.Verbose
	if args.Verbose {
		args.mra_cfg.report_regions()
	}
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
	if e = args.check_rom_path(); e != nil {
		return e
	}
	if !args.SkipPocket {
		e = args.with_pocket_macros(func() error { return args.pck.init(args.mra_cfg, args) })
		if e != nil {
			return e
		}
	}
	parsed_machines, parent_names, e := args.collect_machines()
	if e != nil {
		return e
	}
	if len(args.mra_cfg.Parse.Sourcefile) == 0 {
		parsed_machines = append(parsed_machines, ParsedMachine{machine: &MachineXML{},
			err: fmt.Errorf("no sourcefile in the [parse] section")})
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
	if args.Verbose || len(parsed_machines) == 0 {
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
		all_errors = common.JoinErrors(all_errors, args.with_pocket_macros(args.pck.save_pocket))
	}
	return all_errors
}

// make_macros leaves the MiSTer macros active and keeps the Pocket ones,
// unless the core skips the Pocket. MRA files go with release cores: debug
// lines in macros.def do not apply
func (args *Args) make_macros() error {
	if !args.SkipPocket {
		e := macros.MakeMacros(args.Core, pocket_target, macros.JTFRAME_RELEASE)
		if e != nil {
			return fmt.Errorf("%s target: %w", pocket_target, e)
		}
		args.SkipPocket = macros.IsSet("JTFRAME_SKIP")
		args.pocket_macros = macros.Backup()
	}
	e := macros.MakeMacros(args.Core, mra_target, macros.JTFRAME_RELEASE)
	args.mra_macros = macros.Backup()
	return e
}

// with_pocket_macros runs f with the Pocket macros active
func (args *Args) with_pocket_macros(f func() error) error {
	args.pocket_macros()
	defer args.mra_macros()
	return f()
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
	root := make_romless_mra(machine, args.mra_cfg)
	if e := dump_mra(args, machine, args.mra_cfg, root, nil); e != nil {
		return e
	}
	return dump_verilog_header(args.Core, args.mra_cfg.Header)
}

func (cfg Mame2MRA) is_romless() bool {
	return len(cfg.Parse.Sourcefile) == 0 && len(cfg.ROM.Regions) == 0
}

func romless_mra_name(cfg Mame2MRA, corename string) string {
	if cfg.Global.Platform != "" {
		return cfg.Global.Platform
	}
	return "jt" + corename
}

func make_romless_mra(machine *MachineXML, cfg Mame2MRA) *XMLNode {
	root := MakeNode("misterromdescription")
	make_about_node(&root, cfg.Global)
	root.AddNode("name", machine.Description)
	root.AddNode("setname", machine.Name)
	set_rbfname(&root, cfg)
	return &root
}

////////////////////////////////////
// Command line arguments

func parse_args(args *Args) {
	release_dir := filepath.Join(os.Getenv("JTROOT"), "release")
	if args.JTbin {
		release_dir = os.Getenv("JTBIN")
	}
	args.cheatdir = filepath.Join(release_dir, "games", "mame")
	args.outdir = filepath.Join(release_dir, "mra")
	args.altdir = filepath.Join(args.outdir, "_alternatives")
	args.pocketdir = filepath.Join(release_dir, "pocket", "raw")
	args.firmware_dir = common.CorePath(args.Core, "firmware")
}

func dump_verilog_header(corename string, hdr HeaderCfg) error {
	game, e := common.GameModule(corename)
	if e != nil {
		return e
	}
	bb, e := hdr.MakeVerilog(game)
	if e != nil {
		return e
	}
	if len(bb) == 0 {
		return nil
	}
	fname := "jt" + corename + "_header.v"
	fname = common.CorePath(corename, "hdl", fname)
	if e := os.MkdirAll(filepath.Dir(fname), 0775); e != nil {
		return e
	}
	return os.WriteFile(fname, bb, 0664)
}
