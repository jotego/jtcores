/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"encoding/xml"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
)

type MachineXML struct {
	Name         string       `xml:"name,attr"`
	Cloneof      string       `xml:"cloneof,attr"`
	Sourcefile   string       `xml:"sourcefile,attr"`
	Description  string       `xml:"description"`
	Year         string       `xml:"year"`
	Manufacturer string       `xml:"manufacturer"`
	Rom          []MameROM    `xml:"rom"`
	Devices      []MameDevice `xml:"device_ref"`
	Chip         []struct {
		Type  string `xml:"type,attr"`
		Tag   string `xml:"tag,attr"`
		Name  string `xml:"name,attr"`
		Clock int    `xml:"clock,attr"`
	} `xml:"chip"`
	Display MameDisplay `xml:"display"`
	Sound   struct {
		Channels int `xml:"channels"`
	} `xml:"sound"`
	Input struct {
		Players int `xml:"players,attr"`
		Control []struct {
			Type    string `xml:"type,attr"`
			Buttons int    `xml:"buttons,attr"`
			Ways    string `xml:"ways,attr"`
		} `xml:"control"`
	} `xml:"input"`
	Dipswitch []MachineDIP `xml:"dipswitch"`
	// exclude pinballs
	Ismechanical bool `xml:"ismechanical,attr"`
}

// implements Matcher interface
func (machine *MachineXML) IsMatch(m Matchable) bool {
	return m.Match(machine) > 0
}

type MameROM struct {
	Name       string `xml:"name,attr"`
	Crc        string `xml:"crc,attr"`
	Sha1       string `xml:"sha1,attr"`
	Region     string `xml:"region,attr"`
	Size       int    `xml:"size,attr"`
	Offset_str string `xml:"offset,attr"`
	Status     string `xml:"status,attr"`
	Offset     int
	// filled by mame2mra.go
	group        int // interleave group to which the ROM belongs
	wlen         int // word length in bytes
	clen         int // byte count to dump
	used         int // consumed bytes
	split_offset int
	show_len     bool
	add_offset   int
	mapstr       string
}

type MameDevice struct {
	Name string `xml:"name,attr"`
}

type MameDisplay struct {
	Rotate int `xml:"rotate,attr"`
	Width  int `xml:"width,attr"`
	Height int `xml:"height,attr"`
}

type MachineDIP struct {
	Name      string   `xml:"name,attr"`
	Tag       string   `xml:"tag,attr"`
	Mask      int      `xml:"mask,attr"`
	Condition struct { // The meaning of some DIP switches may change upon other switches' value
		Tag      string `xml:"tag,attr"`
		Mask     int    `xml:"mask,attr"`
		Relation string `xml:"relation,attr"`
		Value    int    `xml:"value,attr"`
	} `xml:"condition"`
	Diplocation []Diplocation `xml:"diplocation"`
	Dipvalue    MAMEDIPValues `xml:"dipvalue"`
	// calculated by JTFRAME after reading XML
	lsb, msb, full_mask, offset int
}

type MAMEDIPValues []MAMEDIPValue

type MAMEDIPValue struct {
	Name    string `xml:"name,attr"`
	Value   int    `xml:"value,attr"`
	Default string `xml:"default,attr"`
}

func (this MAMEDIPValues) Len() int {
	return len(this)
}

func (this MAMEDIPValues) Swap(i, j int) {
	aux := this[j]
	this[j] = this[i]
	this[i] = aux
}

func (this MAMEDIPValues) Less(i, j int) bool {
	return this[i].Value < this[j].Value
}

type Diplocation struct {
	Name   string `xml:"name,attr"`
	Number int    `xml:"number,attr"`
}

func (machine *MachineXML) Find(machine_options []Selectable) int {
	for k, option := range machine_options {
		if option.Match(machine) > 0 {
			return k
		}
	}
	return -1
}

type MameXML struct {
	Machine []MachineXML
}

// Extractor reads machines from a MAME XML dump. Version holds the MAME
// build of the last <mame> header read
type Extractor struct {
	Version string
	decoder *xml.Decoder
	file    *os.File
}

const default_mame_version = "0.232"

// converts 0.232 to 0232
func mra_mame_version(version string) string {
	return "0" + version[2:]
}

func (this *MachineXML) Dial() bool {
	for _, each := range this.Input.Control {
		switch strings.ToLower(each.Type) {
		case "dial", "positional":
			return true
		}
	}
	return false
}

func (this *MachineXML) HasPaddle() bool {
	for _, each := range this.Input.Control {
		switch strings.ToLower(each.Type) {
		case "paddle":
			return true
		}
	}
	return false
}

// Extracts Machine structs from MAME XML dumps
// call it with the path to mame.xml
func NewExtractor(path string) (*Extractor, error) {
	var err error
	ex := Extractor{Version: default_mame_version}
	ex.file, err = os.Open(path)
	if err != nil {
		return nil, fmt.Errorf("cannot open MAME XML file '%s': %w", path, err)
	}
	ex.decoder = xml.NewDecoder(ex.file)
	return &ex, nil
}

func (ex *Extractor) Close() {
	if ex.file != nil {
		ex.file.Close()
	}
}

// Extract returns the next machine that matches cfg, or nil at the end
func (ex *Extractor) Extract(cfg ParseCfg) (*MachineXML, error) {
	var machine MachineXML
	dump := false
loop_machines:
	for {
		token, e := ex.decoder.Token()
		if e == io.EOF {
			break
		}
		if e != nil {
			return nil, e
		}
		switch se := token.(type) {
		case xml.StartElement:
			switch se.Name.Local {
			case "mame":
				{
					for _, a := range se.Attr {
						if a.Name.Local == "build" {
							ex.Version = a.Value[0:5]
						}
					}
				}
			case "machine":
				{
					if len(cfg.Sourcefile) != 0 {
						for _, v := range se.Attr {
							if v.Name.Local == "sourcefile" && match_sourcefile(cfg.Sourcefile, v.Value) {
								dump = true
							}
						}
					}
					if dump {
						if e := ex.decoder.DecodeElement(&machine, &se); e != nil {
							return nil, e
						}
						device_ok := len(cfg.Mustbe.Devices) == 0
					device_check:
						for _, each := range cfg.Mustbe.Devices {
							re := regexp.MustCompile(each)
							for _, check := range machine.Devices {
								if re.MatchString(check.Name) {
									device_ok = true
									break device_check
								}
							}
						}
						if device_ok && !machine.Ismechanical {
							tidyup(&machine)
							break loop_machines
						} else {
							machine = MachineXML{}
							dump = false
						}
					}
				}
			}
		}
	}
	if dump {
		return &machine, nil
	}
	return nil, nil
}

// match_sourcefile tells whether the base name of a MAME source file
// matches the whole of any regular expression in [parse] sourcefile
func match_sourcefile(patterns []string, sourcefile string) bool {
	base := filepath.Base(sourcefile)
	for _, each := range patterns {
		if regexp.MustCompile("^(?:" + each + ")$").MatchString(base) {
			return true
		}
	}
	return false
}

func tidyup(machine *MachineXML) {
	if len(machine.Rom) > 0 {
		// Convert offset rom hex string to decimal
		for k := 0; k < len(machine.Rom); k++ {
			r := &machine.Rom[k]
			v, _ := strconv.ParseInt(r.Offset_str, 16, 32)
			r.Offset = int(v)
		}
		// Sort ROMs by region, and then by offset
		sort.Slice(machine.Rom, func(p, q int) bool {
			if machine.Rom[p].Region == machine.Rom[q].Region {
				return machine.Rom[p].Offset < machine.Rom[q].Offset
			} else {
				return machine.Rom[p].Region < machine.Rom[q].Region
			}
		})
	}
	// The DIP switch values may not be in order in the XML
	for k, _ := range machine.Dipswitch {
		sort.Sort(machine.Dipswitch[k].Dipvalue)
	}
	// Remove / from game descriptions
	machine.Description = strings.ReplaceAll(machine.Description, "/", "-")
}
