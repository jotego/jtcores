/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import "testing"

// A register byte at the header length is out of bounds
func Test_header_reg_offset_at_length(t *testing.T) {
	reg := HeaderReg{Name: "r", Pos: "4[1:0]"}
	if e := reg.calc_pos(); e != nil {
		t.Fatal(e)
	}
	defer func() {
		if r := recover(); r != nil {
			t.Fatalf("panic: %v", r)
		}
	}()
	if e := reg.apply_value_to_header(make([]byte, 4), 1); e == nil {
		t.Error("expected an error")
	}
}

// Header data that does not fit is an error, not a panic or a silent cut
func Test_header_data_out_of_bounds(t *testing.T) {
	for _, each := range []struct {
		offset int
		data   string
	}{{8, "01"}, {6, "01 02 03"}, {-1, "01"}} {
		hdr := HeaderCfg{Data: []HeaderData{{Offset: each.offset}}}
		hdr.Data[0].Data = each.data
		func() {
			defer func() {
				if r := recover(); r != nil {
					t.Errorf("offset %d: panic: %v", each.offset, r)
				}
			}()
			if _, e := hdr.parse_data(make([]byte, 8), &MachineXML{}); e == nil {
				t.Errorf("offset %d, data %s: expected an error", each.offset, each.data)
			}
		}()
	}
	hdr := HeaderCfg{Data: []HeaderData{{Offset: 6}}}
	hdr.Data[0].Data = "01 02"
	got, e := hdr.parse_data(make([]byte, 8), &MachineXML{})
	if e != nil || got[6] != 1 || got[7] != 2 {
		t.Errorf("data at the end: got % X, %v", got, e)
	}
}
