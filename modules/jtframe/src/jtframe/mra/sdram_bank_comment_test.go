/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"strings"
	"testing"

	"jotego/jtframe/xmlnode"
)

// Only the *_START macros get a comment, sorted by name, whatever the map order
func Test_sdram_bank_comment_sorted(t *testing.T) {
	macros := map[string]string{
		"JTFRAME_BA3_START":  "0x80000",
		"JTFRAME_BA1_START":  "0x80000",
		"JTFRAME_PROM_START": "0x80000",
		"JTFRAME_BA2_START":  "0x80000",
		"JTFRAME_HEADER":     "32",
		"JTFRAME_IOCTL_RD":   "0x80000",
		"OTHER":              "0x80000",
		"PCM_START":          "0x80000",
	}
	expected := "JTFRAME_BA1_START JTFRAME_BA2_START JTFRAME_BA3_START JTFRAME_PROM_START PCM_START"
	for k := range 50 {
		root := xmlnode.MakeNode("rom")
		sdram_bank_comment(&root, 0x80000, macros)
		sdram_bank_comment(&root, 0x80000, macros) // added only once
		names := make([]string, 0, 4)
		for _, each := range root.GetChildren() {
			if !each.IsComment() {
				t.Fatalf("unexpected node %s", each.GetName())
			}
			names = append(names, each.GetName())
		}
		if got := strings.Join(names, " "); got != expected {
			t.Fatalf("run %d\ngot      %s\nexpected %s", k, got, expected)
		}
	}
}
