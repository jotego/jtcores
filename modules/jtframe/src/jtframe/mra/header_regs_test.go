/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"strings"
	"testing"
)

func Test_header_register_dev(t *testing.T) {
	hdr := HeaderCfg{Registers: []HeaderReg{{
		Name: "dec",
		Pos:  "2[2:0]",
		Values: []HeaderRegValue{
			{Dev: "fd1089a", Value: 2},
			{Dev: "fd1094", Value: 4},
			{Selectable: Selectable{Setname: "special"}, Dev: "fd1094", Value: 5},
		},
	}}}
	fd1094 := []MameDevice{{Name: "z80"}, {Name: "fd1094"}}
	for _, tc := range []struct {
		machine MachineXML
		want    byte
	}{
		{MachineXML{Name: "none"}, 0},
		{MachineXML{Name: "a", Devices: []MameDevice{{Name: "fd1089a"}}}, 2},
		{MachineXML{Name: "b", Devices: fd1094}, 4},
		{MachineXML{Name: "special", Devices: fd1094}, 5},
		{MachineXML{Name: "special"}, 0},
	} {
		got, e := hdr.parse_regs(make([]byte, 4), &tc.machine)
		if e != nil {
			t.Fatal(e)
		}
		if got[2] != tc.want {
			t.Errorf("%s: got %d, want %d", tc.machine.Name, got[2], tc.want)
		}
	}
}

func Test_header_register_fill(t *testing.T) {
	hdr := HeaderCfg{Registers: []HeaderReg{
		{Name: "mode", Pos: "0[1:0]", Values: []HeaderRegValue{{Selectable: Selectable{Setname: "a"}, Value: 1}}},
		{Name: "read", Pos: "1[1:0]"},
	}}
	for name, want := range map[string]byte{"a": 0xfd, "b": 0xfc} {
		got, e := hdr.parse_regs(make_byte_slice(0xff, 4), &MachineXML{Name: name})
		if e != nil {
			t.Fatal(e)
		}
		if got[0] != want || got[1] != 0xff {
			t.Errorf("%s: got % X, want %02X FF", name, got[:2], want)
		}
	}
}

func Test_header_register_overlap(t *testing.T) {
	value := []HeaderRegValue{{Value: 1}}
	data := []HeaderData{{Offset: 12, RawData: RawData{Data: "01 02"}}, {Offset: 14, Pcb_id: true}}
	table := HeaderOffset{Start: 0, Regions: []string{"a", "b"}}
	for _, tc := range []struct {
		name, want string
		length     int
		regs       []HeaderReg
	}{
		{"separate bits", "", 20, []HeaderReg{{Name: "a", Pos: "15[0]", Values: value}, {Name: "b", Pos: "15[2:1]", Values: value}}},
		{"same bit", "a and b overlap at 15[1]", 20, []HeaderReg{{Name: "a", Pos: "15[1:0]"}, {Name: "b", Pos: "15[3:1]"}}},
		{"parts of one register", "overlap", 20, []HeaderReg{{Name: "a", Pos: "15[1:0],15[1]"}}},
		{"value on data", "header.data", 20, []HeaderReg{{Name: "a", Pos: "13[0]", Values: value}}},
		{"value on the PCB index", "header.data", 20, []HeaderReg{{Name: "a", Pos: "14[7]", Values: value}}},
		{"value on the offset table", "header.offset", 20, []HeaderReg{{Name: "a", Pos: "3[0]", Values: value}}},
		{"value on the offset table padding", "header.offset", 20, []HeaderReg{{Name: "a", Pos: "9[0]", Values: value}}},
		{"data read by a register", "", 20, []HeaderReg{{Name: "a", Pos: "13[0]"}, {Name: "pcb", Pos: "14[2:0]"}}},
		{"out of the header", "does not fit", 20, []HeaderReg{{Name: "a", Pos: "16[0]"}}},
		{"last byte", "", 256, []HeaderReg{{Name: "a", Pos: "251[0]", Values: value}}},
		{"first byte of the JTFRAME block", "does not fit", 20, []HeaderReg{{Name: "a", Pos: "16[7:0]"}}},
		{"header too long", "256 bytes", 260, []HeaderReg{{Name: "a", Pos: "15[0]"}}},
	} {
		hdr := HeaderCfg{len: tc.length, Registers: tc.regs, Data: data, Offset: table}
		e := hdr.validate_registers()
		if tc.want == "" {
			if e != nil {
				t.Errorf("%s: unexpected error %v", tc.name, e)
			}
			continue
		}
		if e == nil || !strings.Contains(e.Error(), tc.want) {
			t.Errorf("%s: got %v, want an error with %q", tc.name, e, tc.want)
		}
	}
}
