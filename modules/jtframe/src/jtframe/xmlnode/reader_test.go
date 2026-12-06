/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package xmlnode

import (
	"strings"
	"testing"
)

func Test_read_stream(t *testing.T) {
	example := `<root><a1><a1.1 turbo="on" other="off"/><a1.2/></a1><a2>abc</a2></root>`
	n, e := read_stream(strings.NewReader(example))
	if e != nil {
		t.Error(e)
		return
	}
	if n.name != "root" {
		t.Errorf("wrong root")
	}
	if len(n.children) != 2 {
		t.Errorf("wrong children")
		return
	}
	if n.children[0].name != "a1" {
		t.Errorf("wrong a1")
	}
	if n.children[1].name != "a2" {
		t.Errorf("wrong a2")
	}
	if n.children[1].text != "abc" {
		t.Errorf("wrong a2 text")
	}
	if len(n.children[0].children) != 2 {
		t.Errorf("wrong a1 children")
		return
	}
	if n.children[0].children[0].name != "a1.1" {
		t.Errorf("wrong a1.1")
	}
	if len(n.children[0].children[0].attr) != 2 {
		t.Errorf("wrong attributes a1.1")
		return
	}
	if n.children[0].children[0].attr[0].Name != "turbo" {
		t.Errorf("wrong turbo on a1.1")
		return
	}
	if n.children[0].children[0].attr[0].Value != "on" {
		t.Errorf("wrong turbo on a1.1")
		return
	}
	if n.children[0].children[0].attr[1].Name != "other" {
		t.Errorf("wrong other on a1.1")
		return
	}
	if n.children[0].children[0].attr[1].Value != "off" {
		t.Errorf("wrong other on a1.1")
		return
	}
	if n.children[0].children[1].name != "a1.2" {
		t.Errorf("wrong a1.2")
	}
}

// A dumped tree reads back to the same tree
func Test_read_dump_roundtrip(t *testing.T) {
	root := MakeNode("misterromdescription")
	root.AddNode("name", `Game "Deluxe" \ edition`)
	rom := root.AddNode("rom").AddAttr("index", "0").AddAttr("zip", `a"b\c.zip`)
	rom.AddNode("part").AddAttr("name", "a.bin")
	rom.AddNode("part").SetText("00 01 02 03\n04 05 06 07\n").SetIndent()
	sw := root.AddNode("switches")
	sw.AddNode("dip").AddAttr("name", "Lives").AddAttr("ids", "3,4")
	dumped := root.Dump()
	n, e := read_stream(strings.NewReader(dumped))
	if e != nil {
		t.Fatal(e)
	}
	if again := n.Dump(); again != dumped {
		t.Errorf("read and dump changed the file\ngot:\n%s\nexpected:\n%s", again, dumped)
	}
}

// Text split by a comment is kept whole
func Test_read_text_around_comment(t *testing.T) {
	n, e := read_stream(strings.NewReader(`<a>ab<!-- c -->cd</a>`))
	if e != nil {
		t.Fatal(e)
	}
	if n.GetText() != "abcd" {
		t.Errorf("got text %q", n.GetText())
	}
}
