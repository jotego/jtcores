/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"strings"
	"testing"

	"jotego/jtframe/macros"
	. "jotego/jtframe/xmlnode"
)

func embed_machine() *MachineXML {
	return &MachineXML{Name: "emb", Rom: []MameROM{
		{Name: "k.bin", Region: "key", Size: 20, Crc: "11111111"},
		{Name: "m.bin", Region: "maincpu", Size: 1024, Crc: "22222222"},
		{Name: "g.bin", Region: "gfx", Size: 1024, Crc: "33333333"},
	}}
}

func embed_cfg(t *testing.T, embed []string, order []string, header string) Mame2MRA {
	saved := macros.CopyToMap()
	t.Cleanup(func() { macros.MakeFromMap(saved) })
	macros.MakeFromMap(map[string]string{"JTFRAME_HEADER": header})
	var cfg Mame2MRA
	cfg.ROM.Order = order
	cfg.Header.len = macros.GetInt("JTFRAME_HEADER")
	cfg.Header.Fill = 0xff
	cfg.Header.Embed = embed
	cfg.Header.Offset = HeaderOffset{Bits: 10, Reverse: true, Regions: []string{"maincpu", "gfx"}}
	return cfg
}

func header_text(root *XMLNode) string {
	rom := root.Child("rom")
	return strings.Join(strings.Fields(rom.Child("part").GetText()), "")
}

func Test_header_embed(t *testing.T) {
	// reference: key inside the stream, header of 44 bytes and the block
	ref := MakeNode("misterromdescription")
	cfg := embed_cfg(t, nil, []string{"key", "maincpu", "gfx"}, "48")
	if e := make_ROM(&ref, embed_machine(), cfg, &Args{}); e != nil {
		t.Fatal(e)
	}
	// embedded: header of 68 bytes, 44 inline
	emb := MakeNode("misterromdescription")
	cfg = embed_cfg(t, []string{"key"}, []string{"maincpu", "gfx"}, "68")
	if e := make_ROM(&emb, embed_machine(), cfg, &Args{}); e != nil {
		t.Fatal(e)
	}
	rh, eh := header_text(&ref), header_text(&emb)
	if len(rh) != 44*2 || len(eh) != 44*2 {
		t.Fatalf("inline header lengths %d, %d", len(rh)/2, len(eh)/2)
	}
	// offsets are in 1kB units: the 20 bytes of the key do not move them
	if rh[:10] != eh[:10] {
		t.Errorf("offset table moved: %s vs %s", rh[:10], eh[:10])
	}
	// the key part comes right after the header and the stream goes on without it
	parts := emb.Child("rom").GetChildren()
	var names []string
	for _, p := range parts {
		if n := p.GetAttr("name"); n != "" {
			names = append(names, n)
		}
	}
	if strings.Join(names, ",") != "k.bin,m.bin,g.bin" {
		t.Errorf("wrong part order %v", names)
	}
	if strings.Contains(emb.Dump(), "key - starts at 0x0") == false {
		t.Errorf("key not at the start")
	}
}

func Test_header_embed_too_big(t *testing.T) {
	root := MakeNode("misterromdescription")
	cfg := embed_cfg(t, []string{"key"}, []string{"maincpu", "gfx"}, "16")
	if e := make_ROM(&root, embed_machine(), cfg, &Args{}); e == nil {
		t.Error("embedded region larger than JTFRAME_HEADER must fail")
	}
}

func Test_header_embed_missing_region_keeps_length(t *testing.T) {
	m := embed_machine()
	m.Rom = m.Rom[1:]
	root := MakeNode("misterromdescription")
	cfg := embed_cfg(t, []string{"key"}, []string{"maincpu", "gfx"}, "68")
	if e := make_ROM(&root, m, cfg, &Args{}); e != nil {
		t.Fatal(e)
	}
	if got := len(header_text(&root)); got != 64*2 {
		t.Errorf("inline header is %d bytes", got/2)
	}
}

func Test_validate_header_embed(t *testing.T) {
	var cfg Mame2MRA
	cfg.Header.len = 64
	cfg.Header.Embed = []string{"key"}
	cfg.ROM.Order = []string{"key", "maincpu"}
	if cfg.validate_header_embed() == nil {
		t.Error("embed region in order must fail")
	}
	cfg.ROM.Order = []string{"maincpu"}
	cfg.Header.Offset.Regions = []string{"key"}
	if cfg.validate_header_embed() == nil {
		t.Error("embed region in offset table must fail")
	}
	cfg.Header.Offset.Regions = nil
	if e := cfg.validate_header_embed(); e != nil {
		t.Error(e)
	}
	cfg.Header.len = 0
	if cfg.validate_header_embed() == nil {
		t.Error("embed without JTFRAME_HEADER must fail")
	}
}

// with bits=0 the table shows every byte: the stream restarts at zero after
// the embedded region, so the 20 bytes of the key do not count
func Test_header_embed_table(t *testing.T) {
	root := MakeNode("misterromdescription")
	cfg := embed_cfg(t, []string{"key"}, []string{"maincpu", "gfx"}, "68")
	cfg.Header.Offset.Bits = 0
	if e := make_ROM(&root, embed_machine(), cfg, &Args{}); e != nil {
		t.Fatal(e)
	}
	// maincpu at 0, gfx at 0x400, low byte first, then FFFF up to five entries
	if got := header_text(&root)[:20]; got != "00000004FFFFFFFFFFFF" {
		t.Errorf("wrong offset table %s", got)
	}
}

// a listed start that does not fit in 16 bits after the shift is an error
func Test_header_offset_overflow(t *testing.T) {
	root := MakeNode("misterromdescription")
	cfg := embed_cfg(t, nil, []string{"key", "maincpu", "gfx"}, "48")
	cfg.Header.Offset.Bits = 0
	m := embed_machine()
	m.Rom[1].Size = 0x10000 // gfx starts at 0x10014
	if e := make_ROM(&root, m, cfg, &Args{}); e == nil || !strings.Contains(e.Error(), "gfx") {
		t.Errorf("a start that does not fit in the header table must fail, got %v", e)
	}
}
