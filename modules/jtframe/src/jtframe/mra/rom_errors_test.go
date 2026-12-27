/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"archive/zip"
	"os"
	"path/filepath"
	"testing"

	"jotego/jtframe/xmlnode"
)

func make_test_zip(t *testing.T, dir, name string, files map[string][]byte) {
	f, e := os.Create(filepath.Join(dir, name))
	if e != nil {
		t.Fatal(e)
	}
	defer f.Close()
	w := zip.NewWriter(f)
	for fname, data := range files {
		fw, e := w.Create(fname)
		if e != nil {
			t.Fatal(e)
		}
		fw.Write(data)
	}
	if e := w.Close(); e != nil {
		t.Fatal(e)
	}
}

func make_missing_part_mra(zipname string) *xmlnode.XMLNode {
	root := xmlnode.MakeNode("misterromdescription")
	root.AddNode("setname", "missing_part")
	rom := root.AddNode("rom").AddAttr("index", "0").AddAttr("zip", zipname)
	rom.AddNode("part").AddAttr("name", "a.bin")
	rom.AddNode("part").AddAttr("name", "b.bin")
	return &root
}

// A ROM file missing from the zip is an error, not a short .rom
func Test_RomBytes_missing_part(t *testing.T) {
	dir := t.TempDir()
	make_test_zip(t, dir, "missing_part_rombytes.zip", map[string][]byte{"a.bin": {1, 2}})
	got, e := new_rom_builder(dir, false).build_rom(make_missing_part_mra("missing_part_rombytes.zip"), false)
	if e == nil {
		t.Fatalf("expected an error, got % X", got)
	}
}

// convert_rom writes no .rom file for a set with a missing part, and removes
// the one from an earlier run
func Test_convert_rom_no_short_rom(t *testing.T) {
	root, zipdir := t.TempDir(), t.TempDir()
	t.Setenv("JTROOT", root)
	make_test_zip(t, zipdir, "missing_part_convert.zip", map[string][]byte{"a.bin": {1, 2}})
	rom := filepath.Join(root, "rom", "missing_part.rom")
	if e := os.MkdirAll(filepath.Dir(rom), 0775); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(rom, []byte{9}, 0664); e != nil {
		t.Fatal(e)
	}
	if _, e := new_rom_builder(zipdir, false).convert_rom(make_missing_part_mra("missing_part_convert.zip"), true, false); e == nil {
		t.Error("expected an error")
	}
	if _, e := os.Stat(rom); !os.IsNotExist(e) {
		t.Errorf("%s was left: %v", rom, e)
	}
}

// The MRA flow goes on without an asm_md5 for that set
func Test_produce_mra_rom_nvram_missing_part(t *testing.T) {
	dir := t.TempDir()
	make_test_zip(t, dir, "missing_part_produce.zip", map[string][]byte{"a.bin": {1, 2}})
	args := Args{Rom_path: dir, Md5: true, SkipMRA: true, roms: new_rom_builder(dir, false)}
	d := ParsedMachine{mra_xml: make_missing_part_mra("missing_part_produce.zip")}
	if md5, e := args.produce_mra_rom_nvram(d, nil, Mame2MRA{}); md5 != "" || e != nil {
		t.Errorf("got MD5 %s, error %v", md5, e)
	}
	if find_md5(d.mra_xml, "0") != "" {
		t.Errorf("asm_md5 set:\n%s", d.mra_xml.Dump())
	}
}
