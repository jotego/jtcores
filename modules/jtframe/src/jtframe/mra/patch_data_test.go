/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"bytes"
	"os"
	"strings"
	"testing"

	"jotego/jtframe/macros"
	"jotego/jtframe/xmlnode"
)

func TestSparseTOMLPatchEmitsOnlyChangedRanges(t *testing.T) {
	saved := macros.CopyToMap()
	t.Cleanup(func() { macros.MakeFromMap(saved) })
	macros.MakeFromMap(map[string]string{"JTFRAME_HEADER": "4"})
	cfg, err := NewMRAcfgFromTOML(strings.NewReader(`
[ROM]
patches = [
    { setname = "test", offset = 0, data = "?? AA ?? ?? BB CC ??" },
    { setname = "test", offset = 6, data = "DD  EE" },
    { setname = "test", offset = 8, data = "?? ??" },
    { setname = "test", altversion = "Other", offset = 9, data = "FF ??" },
]`))
	if err != nil {
		t.Fatal(err)
	}
	root := xmlnode.MakeNode("rom")
	make_patches(&root, &MachineXML{Name: "test"}, cfg, Args{})
	patches := root.FindAll("patch")
	if len(patches) != 3 || patches[0].GetAttr("offset") != "0x5" ||
		patches[1].GetAttr("offset") != "0x8" || patches[2].GetText() != "DD  EE" {
		t.Fatalf("unexpected MRA patches:\n%s", root.Dump())
	}
	rom := bytes.Repeat([]byte{0x19}, 14)
	if err := patchrom(&root, &rom); err != nil {
		t.Fatal(err)
	}
	want := []byte{0x19, 0x19, 0x19, 0x19, 0x19, 0xaa, 0x19, 0x19, 0xbb, 0xcc, 0xdd, 0xee, 0x19, 0x19}
	if !bytes.Equal(rom, want) {
		t.Fatalf("patched ROM %x, want %x", rom, want)
	}
	if _, err := NewMRAcfgFromTOML(strings.NewReader(`[ROM]
patches = [{ offset = 0, data = "AA ?B" }]`)); err == nil {
		t.Fatal("accepted a partial byte wildcard")
	}
}

func TestGeneratedPatchCompactsTwoByteGap(t *testing.T) {
	path := t.TempDir() + "/test.toml"
	first := ROMPatch{Selectable: Selectable{Setname: "test"}, Altversion: "Scores", Offset: 2, Data: "BA DC"}
	second := first
	second.Offset, second.Data = 6, "FE DC"
	code := []byte{0x4e, 0x75}
	if err := write_patch_toml(path, []ROMPatch{first, second}, "revision", code); err != nil {
		t.Fatal(err)
	}
	text, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Count(string(text), "[[ROM.patches]]") != 1 || !bytes.Contains(text, []byte(`data = "BA DC ?? ?? FE DC"`)) {
		t.Fatalf("did not compact the two-byte gap:\n%s", text)
	}
	patches, err := read_patch_toml(bytes.NewReader(text), "test", "Scores", 8, "revision", code)
	if err != nil {
		t.Fatal(err)
	}
	if len(patches) != 2 || patches[0].Offset != first.Offset || patches[0].Data != first.Data ||
		patches[1].Offset != second.Offset || patches[1].Data != second.Data {
		t.Fatalf("unexpected expanded generated patches: %+v", patches)
	}
}
