/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"slices"
	"strconv"
	"strings"
	"testing"

	"jotego/jtframe/macros"
	. "jotego/jtframe/xmlnode"
)

func Test_pocket_def_dipsw(t *testing.T) {
	for _, tc := range []struct {
		mra  string
		want int
	}{
		{"ff,ff", 0xffff},
		{"fe,7f", 0x7ffe},
		{"ff,74,ff", 0xff74ff},
		{"12,34,56", 0x563412},
		{"ff,ff,ff,ff", 0xffffffff},
		{"01, 02", 0x0201},
	} {
		if got := pocket_def_dipsw(tc.mra); got != tc.want {
			t.Errorf("%q: got %X, want %X", tc.mra, got, tc.want)
		}
	}
}

// extra DIP switches take their default from the MRA string
func Test_pocket_extra_dip_defaults(t *testing.T) {
	type extra = DipswExtra
	var cfg Mame2MRA
	cfg.Dipsw.Extra = []extra{
		{Name: "OffOn", Options: "Off,On", Bits: "22"},
		{Name: "OnOff", Options: "On,Off", Bits: "9"},
		{Name: "List", Options: "A,B,C,D", Bits: "4,5"},
	}
	machine := &MachineXML{Name: "test"}
	for _, tc := range []struct {
		mra          string
		offon, onoff int
		list         int
	}{
		{"ff,ff,ff", 1, 0, 3},
		{"00,00,00", 0, 1, 0},
		{"20,fd,bf", 0, 1, 2}, // bit 22 clear, bit 9 clear, bits 5:4 = 2
		{"10,02,40", 1, 0, 1},
	} {
		var i Interact
		cnt := 0
		pocket_extra_dips(machine, cfg, pocket_def_dipsw(tc.mra), &cnt, DIP_LIMIT, &i)
		if len(i.Variables) != 3 {
			t.Fatalf("%q: got %d variables", tc.mra, len(i.Variables))
		}
		offon, onoff, list := i.Variables[0], i.Variables[1], i.Variables[2]
		if offon.Type != "check" || offon.Value != 1<<22 || offon.ValueOff != 0 || offon.Defaultval != tc.offon {
			t.Errorf("%q Off,On: %+v, want default %d", tc.mra, offon, tc.offon)
		}
		if onoff.Type != "check" || onoff.Value != 0 || onoff.ValueOff != 1<<9 || onoff.Defaultval != tc.onoff {
			t.Errorf("%q On,Off: %+v, want default %d", tc.mra, onoff, tc.onoff)
		}
		if list.Type != "list" || list.Defaultval != tc.list {
			t.Errorf("%q list: %+v, want default %d", tc.mra, list, tc.list)
		}
	}
}

// MAME DIP switches take their default from the MRA string, which carries
// the TOML overrides
func Test_pocket_mame_dip_defaults(t *testing.T) {
	val := func(name string, v int, def bool) MAMEDIPValue {
		d := MAMEDIPValue{Name: name, Value: v}
		if def {
			d.Default = "yes"
		}
		return d
	}
	// values sorted, as the MAME XML parser leaves them
	machine := &MachineXML{Name: "test", Dipswitch: []MachineDIP{
		{Name: "Flip", Tag: "DSWA", Mask: 0x02, Dipvalue: MAMEDIPValues{val("Off", 2, true), val("On", 0, false)}},
		{Name: "Demo", Tag: "DSWA", Mask: 0x80, Dipvalue: MAMEDIPValues{val("On", 0x80, true), val("Off", 0, false)}},
		{Name: "Lives", Tag: "DSWB", Mask: 0x30, Dipvalue: MAMEDIPValues{val("3", 0x10, false), val("2", 0x20, false), val("1", 0x30, true)}},
		{Name: "Coin", Tag: "DSWB", Mask: 0x01, Dipvalue: MAMEDIPValues{val("A", 0, false), val("B", 0, true), val("C", 1, false)}},
		{Name: "Pause", Tag: "DSWB", Mask: 0x40, Dipvalue: MAMEDIPValues{val("Off", 0x40, true), val("On", 0, false)}},
	}}
	calc_DIP_bits(machine, DipswCfg{})
	for _, tc := range []struct {
		mra                            string
		flip, demo, lives, coin, pause int
	}{
		{"ff,ff", 0, 1, 2, 2, 0},
		{"fd,7f", 1, 1, 2, 2, 0},
		{"ff,df", 0, 1, 0, 2, 0},
		{"7d,ef", 1, 0, 1, 2, 0},
		{"ff,cf", 0, 1, 2, 2, 0}, // 00 matches no option: MAME default
		{"ff,fe", 0, 1, 2, 1, 0}, // options A and B share 0: MAME default B
		{"ff,bf", 0, 1, 2, 2, 1},
		{"7d", 1, 0, 2, 1, 0}, // DSWB not in the MRA value: MAME defaults
	} {
		var i Interact
		cnt := 0
		pocket_mame_dips(machine, Mame2MRA{}, pocket_def_dipsw(tc.mra), 8*len(strings.Split(tc.mra, ",")), &cnt, DIP_LIMIT, &i)
		if len(i.Variables) != 5 {
			t.Fatalf("%q: got %d variables", tc.mra, len(i.Variables))
		}
		flip, demo, lives, coin := i.Variables[0], i.Variables[1], i.Variables[2], i.Variables[3]
		if pause := i.Variables[4]; pause.Type != "check" || pause.Defaultval != tc.pause {
			t.Errorf("%q Pause: %+v, want default %d", tc.mra, pause, tc.pause)
		}
		if coin.Defaultval != tc.coin {
			t.Errorf("%q Coin: %+v, want default %d", tc.mra, coin, tc.coin)
		}
		if flip.Type != "check" || flip.Value != 0 || flip.ValueOff != 2 || flip.Defaultval != tc.flip {
			t.Errorf("%q Flip: %+v, want default %d", tc.mra, flip, tc.flip)
		}
		if demo.Type != "check" || demo.Value != 0x80 || demo.ValueOff != 0 || demo.Defaultval != tc.demo {
			t.Errorf("%q Demo: %+v, want default %d", tc.mra, demo, tc.demo)
		}
		if lives.Type != "list" || lives.Options[1].Value != "0x2000" || lives.Defaultval != tc.lives {
			t.Errorf("%q Lives: %+v, want default %d", tc.mra, lives, tc.lives)
		}
	}
}

// Pocket deletes the same DIP switches as the MRA, including exact
// matches of names that hold glob characters or '/'
func Test_pocket_mame_dip_delete(t *testing.T) {
	val := func(name string, v int) MAMEDIPValue { return MAMEDIPValue{Name: name, Value: v} }
	machine := &MachineXML{Name: "test", Dipswitch: []MachineDIP{
		{Name: "Start Credits (P1&P2)/Extra", Tag: "DSWA", Mask: 0x03, Dipvalue: MAMEDIPValues{val("A", 0), val("B", 1), val("C", 2)}},
		{Name: "Flip [Screen]", Tag: "DSWA", Mask: 0x04, Dipvalue: MAMEDIPValues{val("A", 0), val("B", 4), val("C", 4)}},
		{Name: "Lives", Tag: "DSWA", Mask: 0x30, Dipvalue: MAMEDIPValues{val("1", 0x30), val("2", 0x20), val("3", 0x10)}},
	}}
	var cfg Mame2MRA
	cfg.Dipsw.Delete = []DIPswDelete{{Names: []string{"Start Credits (P1&P2)/Extra", "flip [screen]"}}}
	cfg.Dipsw.Delete[0].Machine = "test"
	calc_DIP_bits(machine, cfg.Dipsw)
	var i Interact
	cnt := 0
	pocket_mame_dips(machine, cfg, 0xff, 8, &cnt, DIP_LIMIT, &i)
	if len(i.Variables) != 1 || i.Variables[0].Name != "Lives" {
		t.Fatalf("got %+v, want only Lives", i.Variables)
	}
}

// Pocket shows the same DIP names and options as the MRA: TOML renames and
// short option names, with the same values
func Test_pocket_mame_dip_names(t *testing.T) {
	val := func(name string, v int, def bool) MAMEDIPValue {
		d := MAMEDIPValue{Name: name, Value: v}
		if def {
			d.Default = "yes"
		}
		return d
	}
	machine := &MachineXML{Name: "test", Dipswitch: []MachineDIP{
		{Name: "Coin A", Tag: "DSWA", Mask: 0x03, Dipvalue: MAMEDIPValues{
			val("2 Coins/1 Credit", 0, false), val("1 Coin/1 Credit", 3, true),
			val("1 Coin/2 Credits", 2, false), val("Free Play", 1, false)}},
		{Name: "Bonus Life", Tag: "DSWA", Mask: 0x0c, Dipvalue: MAMEDIPValues{
			val("20000 and every 70000", 0x0c, true), val("50000 (once)", 0x08, false),
			val("100000, 200000", 0x04, false), val("None", 0, false)}},
	}}
	var cfg Mame2MRA
	cfg.Dipsw.Rename = []DipswCfgRename{{Name: "bonus life", To: "Bonus"}}
	calc_DIP_bits(machine, cfg.Dipsw)
	var i Interact
	cnt := 0
	pocket_mame_dips(machine, cfg, 0xff, 8, &cnt, DIP_LIMIT, &i)
	root := MakeNode("misterromdescription")
	make_switches(&root, machine, cfg, &Args{})
	var mra []string
	for _, dip := range root.FindRecursive("switches").FindAll("dip") {
		mra = append(mra, dip.GetAttr("name")+": "+dip.GetAttr("ids"))
	}
	var pocket []string
	for _, v := range i.Variables {
		opts := make([]string, 4)
		for _, o := range v.Options {
			k, _ := strconv.ParseInt(o.Value, 0, 32)
			opts[int(k)>>(2*len(pocket))] = o.Name
		}
		pocket = append(pocket, v.Name+": "+strings.Join(opts, ","))
	}
	want := []string{"Coin A: 2/1,Free Play,1/2,1/1", "Bonus: None,100k 200k,50k,20k & *70k"}
	if !slices.Equal(mra, want) || !slices.Equal(pocket, want) {
		t.Errorf("MRA %q\nPocket %q\nwant %q", mra, pocket, want)
	}
}

func TestPocketDockQSound(t *testing.T) {
	t.Cleanup(macros.Backup())
	macros.MakeFromMap(nil)
	machine := &MachineXML{Name: "test"}
	var cfg Mame2MRA
	cfg.Dipsw.Extra = []DipswExtra{{Name: "Spinner", Options: "On,Off", Bits: "0"}}
	original := pocket_parse_dips(machine, cfg, "ff", false, 0)
	var pck pocket_run
	pck.make_meta_data(nil, "", &Args{}, false)
	if pck.meta.Core.Framework.Version_required != "1.1" || len(original.Variables) != 2 {
		t.Fatal("Unexpected change for a core without QSound")
	}
	macros.Set("JTFRAME_OSD_QSOUND", "1")
	pck.make_meta_data(nil, "", &Args{}, false)
	if pck.meta.Core.Framework.Version_required != "1.2" {
		t.Fatal("Dock notifications need openFPGA 1.2")
	}
	items := pocket_parse_dips(machine, cfg, "ff", false, 0).Variables
	if len(items) != 3 || items[1].Id != original.Variables[0].Id || items[1].Name != "Spinner" {
		t.Fatalf("Unexpected DIP change %+v", items)
	}
	opt := items[0]
	want := []NameValue{{Name: "TV/Line", Value: "0x0"}, {Name: "Headphones", Value: "0x4000"}, {Name: "Cabinet", Value: "0x8000"}}
	if opt.Id != 1013 || opt.Name != "Dock QSound" || !opt.Enabled || !opt.Persist || opt.Type != "list" ||
		opt.Address != "0xfb000000" || opt.Mask != "0xFFFF3FFF" || opt.Defaultval != 0 || !slices.Equal(opt.Options, want) {
		t.Fatalf("Unexpected QSound list %+v", opt)
	}
}
