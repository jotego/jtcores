/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 01-12-2026 */

package mra

import (
	"reflect"
	"strings"
	"testing"

	"jotego/jtframe/macros"
	"jotego/jtframe/xmlnode"
)

func TestROMRegionFill(t *testing.T) {
	saved := macros.CopyToMap()
	t.Cleanup(func() { macros.MakeFromMap(saved) })
	macros.MakeFromMap(nil)

	cfg, err := NewMRAcfgFromTOML(strings.NewReader(`
[ROM]
order = ["maincpu", "sprites"]
regions = [
    { name = "maincpu", len = 0x20 },
    { name = "sprites", len = 0x40, fill = 0x00 },
]
`))
	if err != nil {
		t.Fatal(err)
	}
	cfg.ROM.Regions[1].start = 0x40
	machine := &MachineXML{Name: "test", Rom: []MameROM{
		{Name: "main.bin", Region: "maincpu", Size: 0x10},
		{Name: "sprites.bin", Region: "sprites", Offset: 0x10, Size: 0x20},
	}}
	root := xmlnode.MakeNode("misterromdescription")
	if err := make_ROM(&root, machine, cfg, Args{}); err != nil {
		t.Fatal(err)
	}

	var fills []string
	for _, part := range root.GetNode("rom").GetChildren() {
		if repeat := part.GetAttr("repeat"); repeat != "" {
			fills = append(fills, strings.TrimSpace(part.GetText())+" x "+repeat)
		}
	}
	want := []string{"FF x 0x10", "FF x 0x20", "00 x 0x10", "00 x 0x10"}
	if !reflect.DeepEqual(fills, want) {
		t.Fatalf("ROM padding = %v, want %v", fills, want)
	}
}
