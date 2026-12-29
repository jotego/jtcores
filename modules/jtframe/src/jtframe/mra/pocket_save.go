/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"bytes"
	_ "embed"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	. "jotego/jtframe/xmlnode"
)

func saveJSON(filename, topname string, data []byte) {
	if len(topname) > 0 {
		buf := bytes.NewBufferString("{\n\t" + `"` + topname + `"` + ":")
		buf.Write(data)
		buf.WriteString("\n}")
		os.WriteFile(filename, buf.Bytes(), 0644)
	} else {
		os.WriteFile(filename, data, 0644)
	}
}

func json_name(raw string) string {
	return pocket_name(raw) + ".json"
}

func pocket_name(raw string) string {
	goodname := strings.Replace(raw, "?", "", -1)
	return strings.Replace(goodname, ":", "", -1)
}

//go:embed pocket_text/LICENSE
var pocket_license string

//go:embed pocket_text/mra_tool.txt
var pocket_mra_tool string

//go:embed pocket_text/orca.txt
var pocket_orca string

//go:embed pocket_text/disclaimer.txt
var pocket_disclaimer string

func saveLicense(path string) {
	os.WriteFile(filepath.Join(path, "LICENSE"), []byte(pocket_license), 0644)
}

func (pck *pocket_run) save_pocket() error {
	var bytestream []byte
	pck.set_scaler_modes()
	meta, pck_dir := &pck.meta, &pck.dir
	platform_name, platform_type := pck.platform_name, pck.platform_type

	// File that defines the platform
	bytestream, _ = json.MarshalIndent(
		Platform{
			Category:     platform_type,
			Name:         platform_name,
			Manufacturer: "JT FPGA",
			Year:         pck.now.Year(),
		},
		"\t", "\t")
	saveJSON(filepath.Join(pck_dir.platform, platform_name+".json"), "platform", bytestream)
	// Files that define the core
	bytestream, _ = json.MarshalIndent(meta.Core, "\t", "\t")
	saveJSON(filepath.Join(pck_dir.cores, "core.json"), "core", bytestream)
	if meta.Updaters.Filename != "" { // list beta.bin for cores in beta phase
		bytestream, _ = json.MarshalIndent(meta.Updaters, "\t", "\t")
		saveJSON(filepath.Join(pck_dir.cores, "updaters.json"), "license", bytestream)
	}

	bytestream, _ = json.MarshalIndent(meta.Audio, "\t", "\t")
	saveJSON(filepath.Join(pck_dir.cores, "audio.json"), "audio", bytestream)

	bytestream, _ = json.MarshalIndent(meta.Data, "\t", "\t")
	saveJSON(filepath.Join(pck_dir.cores, "data.json"), "data", bytestream)

	bytestream, _ = json.MarshalIndent(meta.Input, "\t", "\t")
	saveJSON(filepath.Join(pck_dir.cores, "input.json"), "input", bytestream)

	bytestream, _ = json.MarshalIndent(meta.Interact, "\t", "\t")
	saveJSON(filepath.Join(pck_dir.cores, "interact.json"), "interact", bytestream)

	bytestream, _ = json.MarshalIndent(meta.Video, "\t", "\t")
	saveJSON(filepath.Join(pck_dir.cores, "video.json"), "video", bytestream)

	bytestream, _ = json.MarshalIndent(meta.Variants, "\t", "\t")
	saveJSON(filepath.Join(pck_dir.cores, "variants.json"), "variants", bytestream)

	// Files that define each game for the core
	var rom_readme strings.Builder
	rom_readme.WriteString("Place the following files in this folder:\n\n")
	for _, each := range pck.instances {
		bytestream, _ = json.MarshalIndent(each.inst, "\t", "\t")
		dest_folder := pck_dir.assets
		if each.clone {
			dest_folder = filepath.Join(dest_folder, "_alternatives")
			os.MkdirAll(dest_folder, 0777)
		}
		saveJSON(filepath.Join(dest_folder, json_name(each.desc)), "instance", bytestream)
		if each.mra != "" {
			if e := os.WriteFile(filepath.Join(dest_folder, pocket_name(each.desc)+".mra"), []byte(each.mra), 0644); e != nil {
				return e
			}
		}
		rom_readme.WriteString(each.inst.Data_slots[0].Filename)
		rom_readme.WriteString("\n")
	}
	rom_readme.WriteString(pocket_mra_tool + pocket_disclaimer)
	os.WriteFile(filepath.Join(pck_dir.common, "README"), []byte(rom_readme.String()), 0644)

	for _, each := range pck.interacts {
		bytestream, _ = json.MarshalIndent(each, "\t", "\t")
		dest_folder := pck_dir.presets
		if each.clone {
			dest_folder = filepath.Join(dest_folder, "_alternatives")
			os.MkdirAll(dest_folder, 0777)
		}
		saveJSON(filepath.Join(dest_folder, json_name(each.desc)), "interact", bytestream)
	}

	for _, each := range pck.mappers {
		bytestream, _ = json.MarshalIndent(each, "\t", "\t")
		dest_folder := pck_dir.inputs
		if each.clone {
			dest_folder = filepath.Join(dest_folder, "_alternatives")
			os.MkdirAll(dest_folder, 0777)
		}
		saveJSON(filepath.Join(dest_folder, json_name(each.desc)), "input", bytestream)
	}
	// README file
	var file_readme strings.Builder
	file_readme.WriteString(fmt.Sprintf("%s - Arcade compatible hardware for Pocket FPGA\n", platform_name))
	file_readme.WriteString(`Developed by JOTEGO - https://patreon.com/jotego

The following arcade titles are compatible with this core. Generate
the required .rom file using the mra tool (read below).
Place the *.rom files in `)
	file_readme.WriteString("Assets/" + platform_name + "/common\n\n")

	for _, each := range pck.instances {
		file_readme.WriteString(fmt.Sprintf("%s --> %s\n", each.desc, each.inst.Data_slots[0].Filename))
	}
	file_readme.WriteString("\n" + pocket_mra_tool + pocket_orca + pocket_disclaimer)
	os.WriteFile(filepath.Join(pck_dir.root, platform_name+".txt"), []byte(file_readme.String()), 0644)
	//////// Create shell script to copy each ROM file to the right place
	var cp_script strings.Builder
	cp_script.WriteString(`#!/bin/bash
SRC=.
if [ "$1" = "-u" -o "$1" = "--update" ]; then
	CPUPD=-u
	shift
fi
if [ ! -z "$1" ]; then
	SRC="$1"
	if [ ! -d "$SRC" ]; then
		echo "Error: folder $SRC does not exist"
		exit 1
	fi
fi
`)
	for _, each := range pck.instances {
		cp_script.WriteString(fmt.Sprintf("cp $CPUPD $SRC/%s /media/$USER/POCKET/Assets/%s/common\n", each.inst.Data_slots[0].Filename, platform_name))
	}
	cp_fname := fmt.Sprintf("%s/rom/cp_%s.sh", os.Getenv("JTROOT"), platform_name[2:])
	if e := os.WriteFile(cp_fname, []byte(cp_script.String()), 0744); e != nil {
		fmt.Fprintf(os.Stderr, "Warning: cannot write the Pocket ROM copy script: %v\n", e)
	}
	// Save a copy of the license file in each folder
	saveLicense(pck_dir.cores)
	saveLicense(pck_dir.common)
	saveLicense(pck_dir.assets)
	saveLicense(pck_dir.presets)
	saveLicense(pck_dir.inputs)
	return nil
}

func find_md5(mra *XMLNode, index string) string {
	if mra == nil {
		return ""
	}
	n := rom_by_index(mra, index)
	if n == nil {
		return ""
	}
	return n.GetAttr("asm_md5")
}
