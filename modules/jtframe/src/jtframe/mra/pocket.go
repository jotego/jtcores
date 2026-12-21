/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"jotego/jtframe/betas"
	"jotego/jtframe/common"
	"jotego/jtframe/macros"
	. "jotego/jtframe/xmlnode"
)

const DIP_LIMIT = 14

// pocket_run holds the Pocket files of one core while Convert runs
type pocket_run struct {
	meta                         CoreMetadata
	dir                          pocket_dirs
	platform_name, platform_type string
	now                          time.Time
	instances                    []CoreInstMeta
	interacts                    []Interact
	mappers                      []InputMap
	verbose                      bool
}

type pocket_dirs struct {
	root,
	cores, // JSON files defining the core go here
	common, // .rom files produced by the mra tool go here
	assets, // JSON instance files to load each .rom go here
	presets, // JSON interact files to load each .rom go here
	inputs, // JSON input files to load each .rom go here
	saves, // .sav files for NVRAM go here
	platform string // The platform name and image go here
}

func (pck *pocket_run) make_dir(dir string, delete_first bool) error {
	if dir != "." && dir != "" {
		if delete_first {
			if pck.verbose {
				fmt.Println("First delete the path ", dir)
			}
			if e := os.RemoveAll(dir); e != nil {
				fmt.Println("Couldn't delete path ", dir, "\n\t", e)
			}
		}
		if pck.verbose {
			fmt.Println("Creating path ", dir)
		}
		err := os.MkdirAll(dir, 0777)
		if err != nil && !os.IsExist(err) {
			return fmt.Errorf("while creating Pocket folders: %w", err)
		}
	}
	return nil
}

func copy_image(dst, src string) {
	src = common.FrameworkPath("target", "pocket", "images", src)
	input, err := os.ReadFile(src)
	if err != nil {
		fmt.Println(err, "\n\twhile reading ", src)
		return
	}

	err = os.WriteFile(dst, input, 0644)
	if err != nil {
		fmt.Println(err, "\n\twhile creating ", dst)
		return
	}
}

func set_display_modes(cfg Mame2MRA, video *Video) {
	video.Display_modes = make([]Display_mode, 0, 8)
	for _, each := range cfg.Pocket.Display_modes {
		video.Display_modes = append(video.Display_modes,
			Display_mode{Id: fmt.Sprintf("0x%02x", each)})
	}
	for _, each := range []Display_mode{
		{Id: "0x10"},
		{Id: "0x20"},
		{Id: "0x30"},
		{Id: "0x40"},
		{Id: "0xE0"},
		{Id: "0xE1"}} {
		video.Display_modes = append(video.Display_modes, each)
	}
}

func (pck *pocket_run) init(cfg Mame2MRA, args *Args) error {
	pck.platform_type = "Arcade"
	pck.platform_name = cfg.Global.Platform
	pck.make_meta_data(cfg.ROM.Carts, cfg.ROM.Firmware, args, betas.IsBetaFor(cfg.rbf[2:], "pocket"))
	meta, platform_name := &pck.meta, pck.platform_name
	meta.Core.Metadata.Shortname = platform_name
	meta.Core.Metadata.Url = args.URL
	meta.Core.Metadata.Version = macros.Get("JTFRAME_COMMIT")
	meta.Core.Metadata.Platform_ids[0] = platform_name
	// Scaler video modes
	// 0 = no rotation, no clip
	// 1 = 270 rot, 2=90 rot
	// 3 = no rot, -16 clip
	// 4 = 270 rot, 5=90 rot
	// 6 = no rot, -32 clip
	// 7 = 270 rot

	meta.Video.Scaler_modes[0].Width = macros.GetInt("JTFRAME_WIDTH")
	meta.Video.Scaler_modes[0].Height = macros.GetInt("JTFRAME_HEIGHT")
	meta.Video.Scaler_modes[0].Aspect_w = macros.GetInt("JTFRAME_ARX")
	meta.Video.Scaler_modes[0].Aspect_h = macros.GetInt("JTFRAME_ARY")
	for k := 1; k < 8; k++ {
		meta.Video.Scaler_modes = append(meta.Video.Scaler_modes, meta.Video.Scaler_modes[0])
	}
	meta.Video.Scaler_modes[1].Rotation = 270
	meta.Video.Scaler_modes[2].Rotation = 90
	meta.Video.Scaler_modes[3].Width -= 16
	meta.Video.Scaler_modes[4].Height -= 16
	meta.Video.Scaler_modes[5].Height -= 16
	meta.Video.Scaler_modes[4].Rotation = 270
	meta.Video.Scaler_modes[5].Rotation = 90
	meta.Video.Scaler_modes[7].Rotation = 270
	meta.Video.Scaler_modes[6].Width -= 32
	meta.Video.Scaler_modes[7].Height -= 32
	set_display_modes(cfg, &meta.Video)
	return pck.make_dirs(args.pocketdir)
}

func (pck *pocket_run) make_dirs(pocketdir string) error {
	full_name := "jotego." + pck.platform_name
	platform_name := pck.platform_name
	pck_dir := &pck.dir
	pck_dir.root = pocketdir
	pck_dir.cores = filepath.Join(pocketdir, "Cores", full_name)
	pck_dir.common = filepath.Join(pocketdir, "Assets", platform_name, "common")
	pck_dir.assets = filepath.Join(pocketdir, "Assets", platform_name, full_name)
	pck_dir.presets = filepath.Join(pocketdir, "Presets", full_name,
		"Interact", platform_name, full_name)
	pck_dir.inputs = filepath.Join(pocketdir, "Presets", full_name,
		"Input", platform_name, full_name)
	pck_dir.platform = filepath.Join(pocketdir, "Platforms")
	pck_dir.saves = filepath.Join(pocketdir, "Saves", platform_name, "common")
	images := filepath.Join(pocketdir, "Platforms", "_images")
	for _, each := range []struct {
		dir   string
		clear bool
	}{{pck_dir.cores, false}, {pck_dir.common, true}, {pck_dir.assets, true}, {pck_dir.platform, false},
		{pck_dir.presets, true}, {pck_dir.inputs, true}} {
		if e := pck.make_dir(each.dir, each.clear); e != nil {
			return e
		}
	}
	saveLicense(pck_dir.common)
	// Copy images
	if e := pck.make_dir(images, false); e != nil {
		return e
	}
	copy_image(filepath.Join(images, platform_name+".bin"), "jt-white.bin")
	copy_image(filepath.Join(pck_dir.cores, "icon.bin"), "jt-icon.bin")
	return nil
}

func (pck *pocket_run) pico(data []byte) {
	fname := filepath.Join(os.Getenv("JTROOT"), "release", "pocket", "raw", "Assets", "jtpatreon", "common")
	os.MkdirAll(fname, 0775)
	fname = filepath.Join(fname, "cheat.bin")
	f, _ := os.Create(fname)
	f.Write(data)
	f.Close()
}

func (pck *pocket_run) add(machine *MachineXML, cfg Mame2MRA, args *Args, def_dipsw string, coremod int, mra *XMLNode, rom_md5 string) error {
	meta := &pck.meta
	meta.Core.Cores[0].Name = cfg.rbf
	meta.Core.Cores[0].Filename = strings.ToLower(cfg.rbf) + ".rbf_r"
	// Do not require input files for cores with no ROM set associated
	if mra.Child("rom").GetAttr("zip") == "" {
		meta.Data.Data_slots[0].Required = false
		meta.Data.Data_slots[0].Extensions = []string{"bin"} // this will hide it from the options menu
		meta.Data.Data_slots[1].Required = false
	}
	setname := get_setname_from_mra(mra)
	desc := machine.Description
	clone := machine.Cloneof != "" && !slices.Contains(cfg.Parse.Main_setnames, machine.Name)
	if args.cur_alt_version != "" {
		desc += " (" + args.cur_alt_version + ")"
		clone = true
	}
	inst_meta := CoreInstMeta{
		name:  setname,
		desc:  desc,
		clone: clone,
		inst: CoreInstance{
			Magic: APF_Version,
			Variant_select: VariantSelect{
				Id:     0,
				Select: false,
			},
			Data_slots: []InstSlot{
				{
					Id:       1,
					Filename: setname + ".rom",
					Md5:      rom_md5,
				},
			},
			Memory_writes: []MemWrite{
				{ // this the MOD byte
					// Plus the Pocket goes crazy if there is no write in an instance.json
					Address: "0xf9000000",
					Data:    fmt.Sprintf("0x%X", coremod),
				},
				pocket_button_map(machine, cfg),
				// Default DIP switches cannot go in here, as they get
				// overwritten by the JSON instance file
			},
		},
	}
	if macros.IsInt("JTFRAME_IOCTL_RD") {
		inst_meta.inst.Data_slots = append(inst_meta.inst.Data_slots, InstSlot{
			Id:       2,
			Filename: setname + ".sav",
		})
	}
	if betas.IsBetaFor(cfg.rbf[2:], "pocket") {
		md5sum, _, _, e := betas.Key()
		if e != nil {
			return e
		}
		inst_meta.inst.Data_slots = append(inst_meta.inst.Data_slots, InstSlot{
			Id:       17,
			Filename: "beta.bin",
			Md5:      md5sum,
		})
	}
	if !args.SkipMRA {
		inst_meta.mra = mra_text(args, machine, mra)
	}
	pck.instances = append(pck.instances, inst_meta)
	// New interact
	interact := pocket_parse_dips(machine, cfg, def_dipsw, clone, coremod)
	interact.desc, interact.setname = desc, setname
	pck.interacts = append(pck.interacts, interact)
	// New controller
	mapper := pocket_parse_inputs(machine, cfg)
	mapper.desc, mapper.clone = desc, clone
	pck.mappers = append(pck.mappers, mapper)
	return pck.nvram(machine, cfg, args.Core, setname)
}

// Creates a .nvm file if there are default values for the NVRAM
func (pck *pocket_run) nvram(machine *MachineXML, cfg Mame2MRA, corename, setname string) error {
	if cfg.ROM.Nvram.length == 0 {
		return nil
	}
	save := func(data []byte) error {
		os.MkdirAll(pck.dir.saves, 0775)
		fname := filepath.Join(pck.dir.saves, setname+".sav")
		return os.WriteFile(fname, nvram_fit(data, machine, cfg), 0664)
	}
	// Is there a .nvm file in the cfg folder matching the machine name?
	if rawbytes, e := nvram_file(machine, corename); e == nil {
		if len(rawbytes) != 0 {
			return save(rawbytes)
		}
		return nil
	}
	// Are there explicit default data in the TOML?
	if cfg.ROM.Nvram.Match(machine) == 0 {
		return nil
	}
	if rawbytes := nvram_bytes(machine, cfg); rawbytes != nil {
		return save(rawbytes)
	}
	return nil
}

func (pck *pocket_run) make_meta_data(carts []string, firmware string, args *Args, beta bool) {
	meta := &pck.meta
	now := pck.now
	if beta {
		meta.Updaters.Filename = "beta.bin"
	} else {
		meta.Updaters.Filename = ""
	}
	meta.Core.Magic = APF_Version
	meta.Core.Metadata.Author = "jotego" // lower case, needed by the Pocket
	meta.Core.Metadata.Description = pck.platform_type
	meta.Core.Metadata.Url = args.URL
	meta.Core.Metadata.Date_release = fmt.Sprintf("%04d-%02d-%02d", now.Year(), now.Month(), now.Day())
	meta.Core.Metadata.Platform_ids = []string{"", "jtpatreon"}
	meta.Core.Cores = make([]CoreItem, 1)
	meta.Core.Cores[0].Name = "jtcore"
	meta.Core.Cores[0].Id = 0
	meta.Core.Cores[0].Filename = "jtcore.rbf_r" // This will be replaced later

	meta.Core.Framework.Target_product = "Analogue Pocket"
	meta.Core.Framework.Version_required = "1.1"
	meta.Core.Framework.Dock.Supported = true
	meta.Core.Framework.Hardware.Cartridge_adapter = 0
	meta.Audio.Magic = APF_Version
	meta.Input = InputMap{
		Magic: APF_Version,
		Controllers: []Controller{
			{
				Type:     "default",
				Mappings: []ContMapping{},
			},
		},
	}
	meta.Interact = Interact{
		Magic:     APF_Version,
		Variables: []OSDVariable{},
	}
	meta.Data.Magic = APF_Version
	meta.Data.Data_slots = []Data_slots{
		{
			Name:       "Arcade Game",
			Id:         0,
			Required:   true,
			Parameters: "0x113",
			Extensions: []string{"json"},
		},
		{
			Name:       "ROM",
			Id:         1,
			Required:   true,
			Parameters: "0x108", // read only
			Extensions: []string{"rom"},
			Address:    "0x00000000",
		},
		{
			Name:        "NVRAM",
			Id:          2,
			Required:    false,
			Nonvolatile: true,
			Parameters:  "0x100", // reset after a load
			Extensions:  []string{"sav"},
			Address:     "0x00000000",
		},
		{
			Name:       "CRT config",
			Id:         18,
			Required:   false,
			Filename:   "crtcfg.bin",
			Parameters: "0x1000000", // use jtpatreon platform
			Extensions: []string{"bin"},
			Address:    "0x00000000",
		},
	}
	if macros.GetInt("JTFRAME_CART_OFFSET") != 0 || len(carts) != 0 {
		pck.platform_type = "Handheld"
		meta.Core.Metadata.Description = pck.platform_type
		meta.Data.Data_slots[0] = Data_slots{
			Name:       "Cartridge",
			Id:         4,
			Parameters: "0x09", // OSD load, read only
			Extensions: carts,
			Required:   true,
			Address:    "0x00000000",
		}
		meta.Data.Data_slots[1] = Data_slots{
			Name:       "firmware",
			Id:         1,
			Required:   true,
			Parameters: "0x108", // read only, reset after load
			Extensions: []string{"rom", "bin"},
			Filename:   firmware,
			Address:    "0x00000000",
		}
	}
	if beta {
		meta.Data.Data_slots = append(meta.Data.Data_slots, Data_slots{
			Name:       "JTBETA",
			Id:         17,
			Required:   false,
			Filename:   "beta.bin",
			Parameters: "0x1000000", // use jtpatreon platform
			Extensions: []string{"bin"},
			Address:    "0x00000000",
		})
	}
	meta.Video = Video{
		Magic: APF_Version,
		Scaler_modes: []Scaler_modes{
			{Width: 256,
				Height:   240,
				Aspect_w: 4,
				Aspect_h: 3},
		},
	}
	meta.Variants = Variant{
		Magic:        APF_Version,
		Variant_list: []string{},
	}
}
