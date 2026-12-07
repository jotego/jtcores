/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"bytes"
	"testing"

	"jotego/jtframe/xmlnode"
)

func Test_RomBytes_accepts_embedded_part_without_zip(t *testing.T) {
	root := xmlnode.MakeNode("misterromdescription")
	root.AddNode("setname", "embedded")
	rom := root.AddNode("rom").AddAttr("index", "0").AddAttr("zip", "missing.zip")
	rom.AddNode("part", "85 00 5A FF")
	got, e := new_rom_builder(t.TempDir(), false).build_rom(&root, false)
	if e != nil {
		t.Fatal(e)
	}
	want := []byte{0x85, 0x00, 0x5a, 0xff}
	if !bytes.Equal(got, want) {
		t.Fatalf("embedded ROM mismatch: got % X want % X", got, want)
	}
}

func Test_RomBytes_still_requires_zip_for_named_part(t *testing.T) {
	root := xmlnode.MakeNode("misterromdescription")
	root.AddNode("setname", "named")
	rom := root.AddNode("rom").AddAttr("index", "0").AddAttr("zip", "missing.zip")
	rom.AddNode("part").AddAttr("name", "missing.bin")
	_, e := new_rom_builder(t.TempDir(), false).build_rom(&root, false)
	if e == nil {
		t.Fatal("expected named ROM part to require a zip file")
	}
}

func Test_RomBytes_rejects_out_of_bounds_patch(t *testing.T) {
	dir := t.TempDir()
	for _, offset := range []string{"-1", "3", "4", "invalid"} {
		t.Run(offset, func(t *testing.T) {
			root := xmlnode.MakeNode("misterromdescription")
			root.AddNode("setname", "embedded")
			rom := root.AddNode("rom").AddAttr("index", "0")
			rom.AddNode("part", "85 00 5A FF")
			rom.AddNode("patch", "AA BB").AddAttr("offset", offset)
			if _, e := new_rom_builder(dir, false).build_rom(&root, true); e == nil {
				t.Fatal("expected invalid patch range to fail")
			}
		})
	}
}
