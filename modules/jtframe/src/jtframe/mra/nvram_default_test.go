/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */
package mra

import (
	"bytes"
	"fmt"
	"testing"

	"jotego/jtframe/xmlnode"
)

func TestNvramDefaultBestMatch(t *testing.T) {
	var cfg Mame2MRA
	cfg.ROM.Nvram.Defaults = []RawData{
		{Data: "05", Selectable: Selectable{Setnames: []string{"clonea", "cloneb"}}},
		{Data: "01"},
		{Data: "02", Selectable: Selectable{Machine: "parent"}},
		{Data: "03", Selectable: Selectable{Setname: "clonec"}},
		{Data: "04", Selectable: Selectable{Machines: []string{"other", "third"}}},
		{Data: "", Selectable: Selectable{Setname: "empty"}},
	}
	for _, tc := range []struct{ name, cloneof, want string }{
		{"parent", "", "02"},
		{"clonea", "parent", "05"},
		{"cloneb", "parent", "05"},
		{"clonec", "parent", "03"},
		{"cloned", "parent", "02"},
		{"other", "", "04"},
		{"otherclone", "third", "04"},
		{"empty", "", "01"},
		{"unrelated", "", "01"},
	} {
		m := MachineXML{Name: tc.name, Cloneof: tc.cloneof}
		raw := nvram_default(&m, cfg)
		if raw == nil || raw.Data != tc.want {
			t.Errorf("%s: got %v, want %s", tc.name, raw, tc.want)
		}
	}
	cfg.ROM.Nvram.Defaults = cfg.ROM.Nvram.Defaults[2:]
	m := MachineXML{Name: "unrelated"}
	if raw := nvram_default(&m, cfg); raw != nil {
		t.Errorf("unrelated without generic entry: got %v", raw)
	}
}

func TestNvramSectionForClones(t *testing.T) {
	var cfg Mame2MRA
	cfg.ROM.Nvram.Machines = []string{"pang3"}
	for name, want := range map[string]bool{"pang3": true, "pang3j": true, "sf2": false} {
		m := MachineXML{Name: name}
		if name == "pang3j" {
			m.Cloneof = "pang3"
		}
		if got := cfg.ROM.Nvram.Match(&m) > 0; got != want {
			t.Errorf("%s: got %v want %v", name, got, want)
		}
	}
}

func TestNvramFileSizeForSpecificSet(t *testing.T) {
	cfg, err := NewMRAcfgFromTOML(bytes.NewBufferString(`
[ROM]
nvram = { machines = ["pang3"], sizes = [{ setname = "captcommj", size = 540 }] }
`))
	if err != nil {
		t.Fatal(err)
	}
	cfg.ROM.Nvram.length = 128
	for _, tc := range []struct{ name, parent, size string }{
		{"captcommj", "captcomm", "540"},
		{"captcommjr1", "captcomm", ""},
		{"pang3j", "pang3", "128"},
	} {
		root := xmlnode.MakeNode("misterromdescription")
		make_nvram(&root, &MachineXML{Name: tc.name, Cloneof: tc.parent}, cfg, "test")
		got := ""
		if node := root.GetNode("nvram"); node != nil {
			got = node.GetAttr("size")
		}
		if got != tc.size {
			t.Errorf("%s: size %q, want %q", tc.name, got, tc.size)
		}
	}
}

func TestNvramPatches(t *testing.T) {
	var cfg Mame2MRA
	cfg.ROM.Nvram.Defaults = []RawData{
		{Data: "00 01 02 03", Selectable: Selectable{Machine: "parent"}},
	}
	cfg.ROM.Nvram.Patches = append(cfg.ROM.Nvram.Patches,
		struct {
			Selectable
			Offset int
			Data   string
		}{Selectable{Setnames: []string{"clonea", "cloneb"}}, 1, "a1"},
		struct {
			Selectable
			Offset int
			Data   string
		}{Selectable{Setname: "cloneb"}, 3, "b3"},
		struct {
			Selectable
			Offset int
			Data   string
		}{Selectable{Setname: "clonec"}, 3, "c3 c4"},
	)
	for _, tc := range []struct{ name, want string }{
		{"parent", "00010203"},
		{"clonea", "00a10203"},
		{"cloneb", "00a102b3"},
		{"clonec", "00010203"},
	} {
		cloneof := "parent"
		if tc.name == "parent" {
			cloneof = ""
		}
		m := MachineXML{Name: tc.name, Cloneof: cloneof}
		if got := fmt.Sprintf("%x", nvram_bytes(&m, cfg)); got != tc.want {
			t.Errorf("%s: got %s want %s", tc.name, got, tc.want)
		}
	}
	m := MachineXML{Name: "other"}
	if got := nvram_bytes(&m, cfg); got != nil {
		t.Errorf("other: got %x", got)
	}
}

func TestNvramFitTruncatesToIoctlSize(t *testing.T) {
	var cfg Mame2MRA
	cfg.ROM.Nvram.length = 4
	m := MachineXML{Name: "test"}
	if got := nvram_fit([]byte{1, 2, 3, 4, 5, 6}, &m, cfg); !bytes.Equal(got, []byte{1, 2, 3, 4}) {
		t.Fatalf("got %x", got)
	}
	if got := nvram_fit([]byte{1, 2}, &m, cfg); !bytes.Equal(got, []byte{1, 2}) {
		t.Fatalf("got %x", got)
	}
}
