/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
)

func Test_scaler_modes_follow_crop_axis(t *testing.T) {
	const (
		width8   = COREMOD_8PXL_FRAME << COREMOD_HFRAME_BIT
		width16  = COREMOD_16PXL_FRAME << COREMOD_HFRAME_BIT
		height8  = COREMOD_8PXL_FRAME << COREMOD_VFRAME_BIT
		height16 = COREMOD_16PXL_FRAME << COREMOD_VFRAME_BIT
		ccw      = COREMOD_VERTICAL | COREMOD_XORFLIP
	)
	type size [2]int
	full := size{296, 240}
	tests := []struct {
		name     string
		coremods []int
		want     [8]size
	}{
		{"no crop", []int{0, COREMOD_VERTICAL},
			[8]size{full, full, full, full, full, full, full, full}},
		{"width", []int{0, ccw | width8},
			[8]size{full, full, full, {280, 240}, {280, 240}, {280, 240}, full, full}},
		{"height", []int{COREMOD_VERTICAL | height8, COREMOD_VERTICAL | height8},
			[8]size{full, full, full, {296, 224}, {296, 224}, {296, 224}, full, full}},
		{"wide only", []int{COREMOD_VERTICAL | width16},
			[8]size{full, full, full, full, full, {264, 240}, {264, 240}, {264, 240}}},
		{"narrow and wide", []int{width16, ccw | height8},
			[8]size{full, full, full, {296, 224}, {296, 224}, {296, 224}, {264, 240}, {264, 240}}},
		{"both axes", []int{width8 | height16},
			[8]size{full, full, full, full, full, {280, 208}, {280, 208}, {280, 208}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var pck pocket_run
			pck.meta.Video.Scaler_modes = []Scaler_modes{{Width: 296, Height: 240, Aspect_w: 4, Aspect_h: 3}}
			for _, coremod := range test.coremods {
				if e := pck.add_crop("game", 0x8000|coremod); e != nil {
					t.Fatal(e)
				}
			}
			pck.set_scaler_modes()
			rotations := [8]int{0, 270, 90, 0, 270, 90, 0, 270}
			modes := pck.meta.Video.Scaler_modes
			if len(modes) != len(test.want) {
				t.Fatalf("got %d scaler modes", len(modes))
			}
			for k, want := range test.want {
				got := modes[k]
				if (size{got.Width, got.Height}) != want || got.Rotation != rotations[k] || got.Aspect_w != 4 || got.Aspect_h != 3 {
					t.Errorf("mode %d is %+v, want size %v and rotation %d", k, got, want, rotations[k])
				}
			}
		})
	}
}

func Test_scaler_modes_reject_mixed_axes(t *testing.T) {
	var pck pocket_run
	if e := pck.add_crop("first", COREMOD_8PXL_FRAME<<COREMOD_HFRAME_BIT); e != nil {
		t.Fatal(e)
	}
	if e := pck.add_crop("second", COREMOD_8PXL_FRAME<<COREMOD_VFRAME_BIT); e == nil {
		t.Error("two axes with the same crop size were accepted")
	}
}

func Test_Convert_writes_cropped_scaler_modes(t *testing.T) {
	root := t.TempDir()
	init_test_git(t, root)
	t.Setenv("JTROOT", root)
	t.Setenv("CORES", filepath.Join(root, "cores"))
	t.Setenv("JTFRAME", filepath.Join(root, "modules", "jtframe"))
	for name, data := range map[string]string{
		"cores/crop/cfg/macros.def": "CORENAME=JTCROP\nJTFRAME_VERTICAL\nJTFRAME_WIDTH=296\nJTFRAME_HEIGHT=240\nJTFRAME_LF_HW=9\nJTFRAME_LF_VW=8\n",
		"cores/crop/cfg/mame2mra.toml": `[parse]
sourcefile=["crop.cpp"]
[header]
frames=[{width=8}]
[ROM]
regions=[{name="maincpu"}]
`,
		"doc/mame.xml": `<mame build="0.280"><machine name="crop" sourcefile="crop.cpp"><description>crop</description><rom name="code.bin" size="16" region="maincpu" offset="0"/><display width="296" height="240" rotate="270"/></machine></mame>`,
	} {
		path := filepath.Join(root, name)
		if e := os.MkdirAll(filepath.Dir(path), 0775); e != nil {
			t.Fatal(e)
		}
		if e := os.WriteFile(path, []byte(data), 0664); e != nil {
			t.Fatal(e)
		}
	}
	args := Args{Core: "crop", SkipROM: true, Xml_path: filepath.Join(root, "doc/mame.xml"), Rom_path: filepath.Join(root, "no-rom-directory")}
	if e := args.Convert(); e != nil {
		t.Fatal(e)
	}
	data, e := os.ReadFile(filepath.Join(root, "release/pocket/raw/Cores/jotego.jtcrop/video.json"))
	if e != nil {
		t.Fatal(e)
	}
	var file struct{ Video Video }
	if e := json.Unmarshal(data, &file); e != nil {
		t.Fatal(e)
	}
	modes := file.Video.Scaler_modes
	if len(modes) != 8 {
		t.Fatalf("got %d scaler modes", len(modes))
	}
	if modes[1].Width != 296 || modes[4].Width != 280 || modes[4].Height != 240 || modes[4].Rotation != 270 {
		t.Errorf("wrong scaler modes: %+v", modes)
	}
}
