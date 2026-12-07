/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import "testing"

func TestHeaderRegReadMultiPart(t *testing.T) {
	rom := []byte{0, 0, 0x80, 0x34}
	reg := HeaderReg{Name: "test", Pos: "2[7],3[7:0]"}
	got, e := reg.Read(rom)
	if e != nil {
		t.Fatal(e)
	}
	if want := 0x134; got != want {
		t.Fatalf("got %#x, want %#x", got, want)
	}
	reg.Pos = "4[3:0]"
	if _, e = reg.Read(rom); e == nil {
		t.Fatal("an offset outside the ROM must fail")
	}
}
