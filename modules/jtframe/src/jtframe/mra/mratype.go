/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"encoding/xml"
	"os"
)

// MRA holds the fields that tools read back from MRA files.
// The JSON form is used by jtutil md5, so new fields must skip JSON.
type MRA struct {
	Name    string   `xml:"name"`
	Setname string   `xml:"setname"`
	Rbf     string   `xml:"rbf"`
	Rom     []MRAROM `xml:"rom"`
	Dip     struct {
		Default string `xml:"default,attr"`
	} `xml:"switches"`
}

type MRAROM struct {
	Index      int             `xml:"index,attr"`
	Zip        string          `xml:"zip,attr"`
	Md5        string          `xml:"asm_md5,attr"`
	Parts      []MRAPart       `xml:"part" json:"-"`
	Interleave []MRAInterleave `xml:"interleave" json:"-"`
}

type MRAPart struct {
	Name string `xml:"name,attr"`
	CRC  string `xml:"crc,attr"`
	Text string `xml:",chardata"`
}

type MRAInterleave struct {
	Parts      []MRAPart       `xml:"part"`
	Interleave []MRAInterleave `xml:"interleave"`
}

// ReadMRA parses an MRA file. It always returns a valid pointer
func ReadMRA(fname string) (*MRA, error) {
	buf, e := os.ReadFile(fname)
	if e != nil {
		return &MRA{}, e
	}
	return ParseMRA(buf)
}

// ParseMRA parses the contents of an MRA file. The fields read before
// an error are kept
func ParseMRA(buf []byte) (*MRA, error) {
	var game MRA
	e := xml.Unmarshal(buf, &game)
	return &game, e
}

// FindROM returns the rom element with the given index, or nil
func (m *MRA) FindROM(index int) *MRAROM {
	for i := range m.Rom {
		if m.Rom[i].Index == index {
			return &m.Rom[i]
		}
	}
	return nil
}

// AllParts lists the parts of the rom element, including interleaved ones
func (r MRAROM) AllParts() []MRAPart {
	parts := append([]MRAPart(nil), r.Parts...)
	var visit func([]MRAInterleave)
	visit = func(groups []MRAInterleave) {
		for _, group := range groups {
			parts = append(parts, group.Parts...)
			visit(group.Interleave)
		}
	}
	visit(r.Interleave)
	return parts
}
