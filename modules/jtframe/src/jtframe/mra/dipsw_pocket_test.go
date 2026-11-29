package mra

import "testing"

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
	type extra = struct {
		Selectable
		Name, Options, Bits, Target string
	}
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
