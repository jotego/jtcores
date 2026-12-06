/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"archive/zip"
	"bytes"
	"crypto/md5"
	"errors"
	"fmt"
	"io"
	"log"
	"os"
	"path"
	"path/filepath"
	"strconv"
	"strings"

	. "jotego/jtframe/xmlnode"
)

// rom_builder makes .rom files from MRA ROM nodes. It keeps the zip files
// open until close is called
type rom_builder struct {
	zippath string
	verbose bool
	zips    map[string]*zip.ReadCloser
}

func new_rom_builder(zippath string, verbose bool) *rom_builder {
	return &rom_builder{zippath: zippath, verbose: verbose, zips: make(map[string]*zip.ReadCloser)}
}

// save2disk = false is uselful to update the md5 calculation only
func Mra2rom(root *XMLNode, save2disk bool, zippath string, verbose bool) error {
	bld := new_rom_builder(zippath, verbose)
	defer bld.close()
	_, e := bld.convert_rom(root, save2disk, false)
	return e
}

func (bld *rom_builder) convert_rom(root *XMLNode, save2disk bool, patched_md5 bool) (string, error) {
	rombytes, e := bld.build_rom(root, save2disk || patched_md5)
	if save2disk {
		if e == nil {
			e = rom_file(get_setname_from_mra(root), ".rom", rombytes)
		} else { // never leave a truncated or stale .rom file
			remove_rom_file(get_setname_from_mra(root), ".rom")
		}
		save_nvram(root)
		bld.save_coremod(root)
		make_dip_file(root)
	}
	if e != nil || !patched_md5 || rombytes == nil {
		return "", e
	}
	return fmt.Sprintf("%x", md5.Sum(rombytes)), nil
}

func (bld *rom_builder) save_coremod(root *XMLNode) {
	setname := root.GetNode("setname")
	xml_rom := rom_by_index(root, "1")
	if xml_rom == nil || setname == nil {
		log.Println("Warning: no ROM files associated with machine")
		return
	}
	// main ROM file
	rombytes := make([]byte, 0)
	bld.parts2rom(nil, xml_rom, &rombytes)
	rom_file(setname.GetText(), ".mod", rombytes)
}

func save_nvram(root *XMLNode) {
	setname := root.GetNode("setname")
	// optional default NVRAM
	xml_nvram := rom_by_index(root, "2")
	if xml_nvram == nil {
		return
	}
	xml_nvram = xml_nvram.GetNode("part")
	if xml_nvram == nil || xml_nvram.GetText() == "" {
		return
	}
	rom_file(strings.ToUpper(setname.GetText()), ".RAM", rawdata2bytes(xml_nvram.GetText()))
}

func (bld *rom_builder) build_rom(root *XMLNode, apply_patches bool) ([]byte, error) {
	zippath := bld.zippath
	setname := root.GetNode("setname")
	xml_rom := rom_by_index(root, "0")
	if xml_rom == nil || setname == nil {
		log.Println("Warning: no ROM files associated with machine")
		return nil, nil
	}
	rombytes := make([]byte, 0)
	var zf []*zip.ReadCloser
	if rom_needs_zip(xml_rom) {
		var zipe error
		for each := range strings.SplitSeq(xml_rom.GetAttr("zip"), "|") {
			aux, e := bld.get_zipfile(each)
			if aux != nil {
				zf = append(zf, aux)
			}
			if e != nil {
				if zipe != nil {
					zipe = fmt.Errorf("%s, %s", each, zipe.Error())
				} else {
					zipe = fmt.Errorf("%s", each)
				}
			}
		}
		if len(zf) == 0 {
			return nil, fmt.Errorf("%-10s cannot find %s in path %s", setname.GetText(), zipe.Error(), zippath)
		}
	}
	if bld.verbose {
		fmt.Println("**** Creating .rom file for", setname.GetText())
	}
	e := bld.parts2rom(zf, xml_rom, &rombytes)
	if e != nil {
		return nil, fmt.Errorf("%s: %w", setname.GetText(), e)
	}
	if rombytes == nil {
		return nil, fmt.Errorf("No .rom created for %s\n\n", setname.GetText())
	}
	update_md5(xml_rom, rombytes)
	if len(rombytes)%4 != 0 {
		log.Printf("Warning (%-12s): ROM length is not multiple of four. Analogue Pocket will not load it well\n", setname.GetText())
	}
	if apply_patches {
		if e = patchrom(xml_rom, &rombytes); e != nil {
			return nil, fmt.Errorf("%s: %w\n", setname.GetText(), e)
		}
	}
	return rombytes, nil
}

func rom_needs_zip(n *XMLNode) bool {
	for _, each := range n.GetChildren() {
		switch each.GetName() {
		case "part":
			if each.GetAttr("name") != "" {
				return true
			}
		case "interleave":
			if rom_needs_zip(each) {
				return true
			}
		}
	}
	return false
}

func rom_file(setname string, ext string, rombytes []byte) error {
	os.MkdirAll(filepath.Join(os.Getenv("JTROOT"), "rom"), 0775)
	fout_name := filepath.Join(os.Getenv("JTROOT"), "rom", setname+ext)
	fout, err := os.Create(fout_name)
	if err != nil {
		return err
	}
	fout.Write(rombytes)
	fout.Close()
	return nil
}

func remove_rom_file(setname, ext string) {
	os.Remove(filepath.Join(os.Getenv("JTROOT"), "rom", setname+ext))
}

func update_md5(n *XMLNode, rb []byte) {
	if rb == nil {
		return
	}
	md5sum := md5.Sum(rb)
	n.AddAttr("asm_md5", fmt.Sprintf("%x", md5sum))
}

func patchrom(n *XMLNode, rb *[]byte) error {
	for _, each := range n.GetChildren() {
		if each.GetName() != "patch" {
			continue
		}
		data := rawdata2bytes(each.GetText())
		k, err := strconv.ParseInt(each.GetAttr("offset"), 0, 32)
		if err != nil {
			return fmt.Errorf("invalid ROM patch offset: %w", err)
		}
		if k < 0 || k > int64(len(*rb)-len(data)) {
			return errors.New("Cannot apply patch as it falls outside the .rom file length")
		}
		copy((*rb)[k:], data)
	}
	return nil
}

func (bld *rom_builder) parts2rom(zf []*zip.ReadCloser, n *XMLNode, rb *[]byte) (fail error) {
	for _, each := range n.GetChildren() {
		switch each.GetName() {
		case "part":
			fname := each.GetAttr("name")
			if fname == "" {
				// Convert internal text to bytes
				rep, _ := strconv.ParseInt(each.GetAttr("repeat"), 0, 32)
				if rep == 0 {
					rep = 1
				}
				data := rawdata2bytes(each.GetText())
				// fmt.Printf("Adding rep x len(data) = $%x x $%x\n",rep,len(data))
				for ; rep > 0; rep-- {
					*rb = append(*rb, data...)
				}
			} else {
				data, e := bld.readrom(zf, each)
				fail = errors.Join(fail, e)
				*rb = append(*rb, data...)
			}
		case "interleave":
			if bld.verbose {
				fmt.Printf("\tinterleave found\n")
			}
			data, e := bld.interleave2rom(zf, each)
			fail = errors.Join(fail, e)
			if data == nil {
				*rb = nil
				// fmt.Printf("\t.rom processing stopped\n")
				return // abort
			}
			*rb = append(*rb, data...)
		}
	}
	return fail
}

func (bld *rom_builder) readrom(allzips []*zip.ReadCloser, n *XMLNode) (rdin []byte, fail error) {
	valid_crc := n.GetAttr("crc") != ""
	crc, err := strconv.ParseUint(strings.ToLower(n.GetAttr("crc")), 16, 32)
	if err != nil && valid_crc {
		fmt.Println(err)
	}
	crc = crc & 0xffffffff
	var f *zip.File
lookup:
	// try to find the file using CRC
	for _, each := range allzips {
		if !valid_crc {
			break
		}
		for _, file := range each.File {
			if file.CRC32 == uint32(crc) {
				f = file
				break lookup
			}
		}
	}
	if f == nil {
		// try again just by file name
		fname := n.GetAttr("name")
		if bld.verbose {
			fmt.Printf("\tcannot find file %s (%s) in zip by CRC\n", n.GetAttr("name"), n.GetAttr("crc"))
		}
	lookup_name:
		for _, each := range allzips {
			for _, file := range each.File {
				// only checking the file name, but it may be better to compare
				// the subfolder where the file is, in order to match the setname
				if path.Base(file.Name) == fname {
					f = file
					break lookup_name
				}
			}
		}
		if f == nil {
			fail = fmt.Errorf("\tcannot find file either %s by name or CRC (%s)", fname, n.GetAttr("crc"))
			return nil, fail
		}
	}
	offset, _ := strconv.ParseInt(n.GetAttr("offset"), 0, 32)
	lenght, _ := strconv.ParseInt(n.GetAttr("length"), 0, 32)
	zpart, _ := f.Open()
	var buf bytes.Buffer
	rdcnt, err := io.CopyN(&buf, zpart, int64(f.UncompressedSize64)) // CopyN is needed because using zpart.Read does not return all the data at once
	if err != nil {
		fmt.Println(err)
	}
	if rdcnt != int64(f.UncompressedSize64) {
		fmt.Println("\tzipped data partially read")
	}
	if lenght > int64(f.UncompressedSize64) {
		lenght = int64(f.UncompressedSize64)
	} else if lenght == 0 {
		lenght = int64(f.UncompressedSize64) - offset
	} else {
		lenght += offset
	}
	alldata := buf.Bytes()
	rdin = alldata[offset:lenght]
	if bld.verbose {
		fmt.Printf("\tread %x bytes from %s (%x) read from %x up to %x\n", len(rdin), n.GetAttr("name"), crc, offset, lenght)
	}
	defer zpart.Close()
	return rdin, nil
}

func (bld *rom_builder) interleave2rom(allzips []*zip.ReadCloser, n *XMLNode) (data []byte, fail error) {
	width, _ := strconv.ParseInt(n.GetAttr("output"), 0, 32)
	width = width >> 3
	type finger struct {
		data      []byte
		mapstr    string
		step, pos int
	}
	fingers := make([]finger, 0)
	for _, each := range n.GetChildren() {
		if each.GetName() != "part" {
			continue
		}
		var f finger
		var e error
		f.data, e = bld.readrom(allzips, each)
		fail = errors.Join(fail, e)
		f.mapstr = each.GetAttr("map")
		if len(f.data) == 0 {
			return nil, errors.Join(fail, fmt.Errorf("Skipping ROM generation. Missing files for interleave\n"))
		}
		for _, k := range f.mapstr {
			kint := int(k - '0')
			if kint > f.step {
				f.step = kint
			}
		}
		if bld.verbose {
			fmt.Printf("\tfinger %s len = %X\n", f.mapstr, len(f.data))
		}
		fingers = append(fingers, f)
	}
	if len(fingers) == 0 {
		return nil, errors.Join(fail, fmt.Errorf("Unexpected empty interleave"))
	}
	// map each output byte to the input file that has it
	sel := make([]int, width)
	if bld.verbose {
		for k, each := range fingers {
			fmt.Println("finger ", k, " mapstr = ", each.mapstr)
		}
	}
fingersel_loop:
	for j := 0; j < int(width); j++ {
		for k := 0; k < len(fingers); k++ {
			// fmt.Printf("fingers[%d].mapstr[%d]=%c\n",k,j,fingers[k].mapstr[j])
			if fingers[k].mapstr[j] != '0' {
				sel[j] = k
				continue fingersel_loop
			}
		}
	}
	if bld.verbose {
		fmt.Println("Mapping as ", sel)
	}
	data = make([]byte, 0, len(fingers[0].data))
	jmax := int(width) - 1
interleave_loop:
	for {
		for j := jmax; j >= 0; j-- {
			offs := int(fingers[sel[j]].mapstr[j]-'1') & 0xff
			data = append(data, fingers[sel[j]].data[fingers[sel[j]].pos+offs])
		}
		for j, _ := range fingers {
			fingers[j].pos += fingers[j].step
			if fingers[j].pos >= len(fingers[j].data) {
				break interleave_loop
			}
		}
	}
	// fmt.Printf("Interleaved length %X\n",len(data))
	return data, fail
}
