/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"os"
	"path/filepath"
	"slices"
	"testing"

	"jotego/jtframe/xmlnode"
)

var td struct { // Test Data
	mame MachineDIP
	cfg  DipswCfg
}

func reset_tst_obj() {
	td.mame = MachineDIP{
		Name:     "Maker",
		Dipvalue: []MAMEDIPValue{},
	}
	td.cfg = DipswCfg{
		Rename: []DipswCfgRename{
			{Name: "Maker", To: "Year", Values: []string{"1", "2", "3"}},
		},
	}
}

func Test_dip_rename(t *testing.T) {
	reset_tst_obj()
	td.cfg.rename(&td.mame)
	if td.mame.Name != "Year" {
		t.Errorf("Failed to rename")
	}

	td.mame = MachineDIP{Name: "Other"}
	td.cfg.rename(&td.mame)
	if td.mame.Name != "Other" {
		t.Errorf("Should not rename")
	}

}

func Test_dip_rename_values(t *testing.T) {
	reset_tst_obj()
	td.mame.Dipvalue = []MAMEDIPValue{
		{Name: "a"},
		{Name: "b"},
		{Name: "c"},
	}
	td.cfg.rename(&td.mame)
	ref := td.cfg.Rename[0].Values
	got := make_strings(td.mame.Dipvalue)
	if slices.Compare(ref, got) != 0 {
		t.Errorf("DIP values not overwritten correctly")
	}
}

func make_strings(vv MAMEDIPValues) (ss []string) {
	ss = make([]string, len(vv))
	for k, v := range vv {
		ss[k] = v.Name
	}
	return ss
}

func Test_make_dip_file(t *testing.T) {
	root := xmlnode.MakeNode("misterromdescription")
	root.AddNode("setname").SetText("dipswtester")
	root.AddNode("switches").AddAttr("default", "12,34,56,78")
	rom_folder := filepath.Join(os.Getenv("JTROOT"), "rom")
	os.MkdirAll(rom_folder, 0777)
	expected := filepath.Join(rom_folder, "dipswtester.dip")
	filename := make_dip_file(&root)
	defer os.Remove(filename)
	if filename != expected {
		t.Errorf("Wrong file name. Got %s, expected %s", filename, expected)
	}
	contents, e := os.ReadFile(filename)
	if e != nil {
		t.Error(e)
		return
	}
	if string(contents) != "78563412" {
		t.Log(string(contents))
		t.Errorf("Bad file contents.")
	}
}

func TestDIPFileWordAlignment(t *testing.T) {
	path := filepath.Join(t.TempDir(), "sample.dip")
	for switches, expected := range map[string]string{
		"8f":          "ff8f",
		"ff,fd":       "fdff",
		"ff,f9,ff":    "fffff9ff",
		"78,56,34,12": "12345678",
	} {
		save_dip_file(path, switches)
		if got, err := os.ReadFile(path); err != nil || string(got) != expected {
			t.Errorf("%s: got %q, %v, want %q", switches, got, err, expected)
		}
	}
}
