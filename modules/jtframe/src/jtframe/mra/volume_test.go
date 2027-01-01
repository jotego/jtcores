/* SPDX-FileCopyrightText: 2027 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 1-1-2027 */

package mra

import (
	"strings"
	"testing"

	"jotego/jtframe/macros"
	. "jotego/jtframe/xmlnode"
)

func Test_game_volume(t *testing.T) {
	var cfg Mame2MRA
	cfg.Audio.Volume = []VolumeCfg{
		{Value: 0x23},
		{Selectable: Selectable{Machine: "parent"}, Value: 0x40},
		{Selectable: Selectable{Setname: "clone"}, Value: 0xFF},
	}
	for _, test := range []struct {
		name, parent string
		want         int
	}{
		{"other", "", 0x23},
		{"parent", "", 0x40},
		{"sibling", "parent", 0x40},
		{"clone", "parent", 0xFF},
	} {
		if got := cfg.game_volume(&MachineXML{Name: test.name, Cloneof: test.parent}); got != test.want {
			t.Errorf("%s: got %X, want %X", test.name, got, test.want)
		}
	}
	cfg.Audio.Volume = nil
	if got := cfg.game_volume(&MachineXML{Name: "other"}); got != UNITY_VOLUME {
		t.Errorf("no volume list: got %X", got)
	}
}

func Test_validate_volume(t *testing.T) {
	for _, test := range []struct {
		name          string
		header, value int
		valid         bool
	}{
		{"lowest", 8, MIN_VOLUME, true},
		{"highest", 8, MAX_VOLUME, true},
		{"too quiet", 8, MIN_VOLUME - 1, false},
		{"too loud", 8, MAX_VOLUME + 1, false},
		{"no header", 0, UNITY_VOLUME, false},
	} {
		var cfg Mame2MRA
		cfg.Header.len = test.header
		cfg.Audio.Volume = []VolumeCfg{{Value: test.value}}
		if e := cfg.validate_volume(); (e == nil) != test.valid {
			t.Errorf("%s: %v", test.name, e)
		}
	}
}

func Test_header_block(t *testing.T) {
	no_key := embed_machine()
	no_key.Rom = no_key.Rom[1:]
	for _, test := range []struct {
		name    string
		machine *MachineXML
		embed   []string
		before  string
	}{
		{"plain", no_key, nil, ""},
		{"embedded region", embed_machine(), []string{"key"}, "k.bin"},
		{"missing embedded region", no_key, []string{"key"}, ""},
	} {
		root := MakeNode("misterromdescription")
		root.AddNode("setname", "emb")
		cfg := embed_cfg(t, test.embed, []string{"maincpu", "gfx"}, "68")
		cfg.Audio.Volume = []VolumeCfg{{Value: 0x5A}}
		if e := make_ROM(&root, test.machine, cfg, &Args{}); e != nil {
			t.Fatalf("%s: %v", test.name, e)
		}
		var parts []string
		header := 0
		for _, node := range root.Child("rom").GetChildren() {
			if node.IsComment() {
				continue
			}
			if name := node.GetAttr("name"); name != "" {
				parts = append(parts, name)
				if name == "k.bin" {
					header += 20
				}
				continue
			}
			text := strings.Fields(node.GetText())
			header += len(text)
			if len(text) == macros.HEADER_BLOCK {
				parts = append(parts, strings.Join(text, " "))
			}
		}
		want := "5A 00 00 00,m.bin,g.bin"
		if test.before != "" {
			want = test.before + "," + want
		}
		if got := strings.Join(parts, ","); got != want {
			t.Errorf("%s: got %s, want %s", test.name, got, want)
		}
		if header != 68 {
			t.Errorf("%s: header of %d bytes", test.name, header)
		}
		game, e := ParseMRA([]byte(root.Dump()))
		if e != nil {
			t.Fatal(e)
		}
		if got := game.HeaderVolume(); got != 0x5A {
			t.Errorf("%s: read volume %X", test.name, got)
		}
		if got := cfg.Header.payload(root.Child("rom")); len(got) != 2 || got[0].GetAttr("name") != "m.bin" {
			t.Errorf("%s: wrong payload %v", test.name, got)
		}
	}
}

func Test_header_volume_absent(t *testing.T) {
	for _, rom := range []string{
		``,
		`<rom index="1"><part>01 20</part></rom>`,
		`<rom index="0"><part name="a.bin"/></rom>`,
		`<rom index="0"><part>00 01</part><part name="a.bin"/><part repeat="0x100">FF</part></rom>`,
		`<rom index="0"><part>00 01</part><part>02 00 00 00</part></rom>`,
	} {
		game, e := ParseMRA([]byte("<misterromdescription>" + rom + "</misterromdescription>"))
		if e != nil {
			t.Fatal(e)
		}
		if got := game.HeaderVolume(); got != UNITY_VOLUME {
			t.Errorf("%s: got %X", rom, got)
		}
	}
}
