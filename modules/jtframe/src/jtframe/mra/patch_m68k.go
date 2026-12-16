/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"jotego/jtframe/common"
)

type m68kProfile struct {
	Program_size int
	Stock_sha256 string
	Sections     []struct {
		Name           string
		Address, Limit int
	}
	Words []struct {
		Address int
		Values  []uint16
	}
	Scales []struct {
		Start, End, Stride int
		Num, Den           int
		Total              int // When set, scale cumulative endpoints up to a zero terminator.
	}
}

func (args *Args) load_m68k_sources(source patchSource, selected []ParsedMachine) error {
	var all_errors error
	for _, parsed := range selected {
		if parsed.err != nil || parsed.mra_xml == nil {
			continue
		}
		if err := args.load_m68k_asset(source, parsed); err != nil {
			if source.Altversion != "" {
				args.stale_patch_mras[patch_variant_setname(parsed.machine.Name, source.Altversion)] = true
			}
			all_errors = common.JoinErrors(all_errors, fmt.Errorf("%s %q skipped: %w", parsed.machine.Name, source.Altversion, err))
		}
	}
	return all_errors
}

func (args *Args) load_m68k_asset(source patchSource, parsed ParsedMachine) error {
	setname := parsed.machine.Name
	profile_path := filepath.Join(source.Profiles, setname+".toml")
	manifest_path := filepath.Join(source.Patches, setname+".toml")
	profile_data, err := os.ReadFile(profile_path)
	if os.IsNotExist(err) {
		if _, manifest_err := os.Stat(manifest_path); os.IsNotExist(manifest_err) {
			return nil
		}
	}
	if err != nil {
		return err
	}
	var profile m68kProfile
	if err := decode_toml(bytes.NewReader(profile_data), &profile); err != nil {
		return fmt.Errorf("%s: %w", profile_path, err)
	}
	if profile.Program_size <= 0 || profile.Program_size&1 != 0 || profile.Program_size > 0x1000000 {
		return fmt.Errorf("invalid 68000 program size %#x", profile.Program_size)
	}
	rom := rom_by_index(parsed.mra_xml, "0")
	if rom == nil {
		return fmt.Errorf("stock MRA is missing ROM 0")
	}
	if err := source.validate_variant(parsed.mra_xml); err != nil {
		return err
	}
	digest := sha256.New()
	digest.Write(profile_data)
	fmt.Fprintf(digest, "\nheader %d\narchive %s\n", args.mra_cfg.Header.len, rom.GetAttr("zip"))
	for _, part := range rom.GetChildren() {
		if !part.IsComment() && part.GetName() != "patch" {
			fmt.Fprintln(digest, part.Dump())
		}
	}
	for _, part := range parsed.machine.Rom {
		if part.Region == "maincpu" {
			fmt.Fprintf(digest, "%s %s %s %d\n", part.Name, part.Sha1, part.Offset_str, part.Size)
		}
	}
	fingerprint := fmt.Sprintf("%x", digest.Sum(nil))
	if args.GeneratePatches {
		if err := args.generate_m68k_asset(source, parsed, profile, manifest_path, fingerprint); err != nil {
			return err
		}
	}
	manifest, err := os.Open(manifest_path)
	if err != nil {
		return err
	}
	defer manifest.Close()
	patches, err := read_patch_toml(manifest, setname, source.Altversion, profile.Program_size, fingerprint, nil)
	if err != nil {
		return fmt.Errorf("%s: %w", manifest_path, err)
	}
	if source.Altversion == "" {
		for index := range patches {
			patches[index].shared = true
		}
	}
	args.mra_cfg.ROM.Patches = append(args.mra_cfg.ROM.Patches, patches...)
	return nil
}

func (args *Args) generate_m68k_asset(source patchSource, parsed ParsedMachine, profile m68kProfile, manifest, fingerprint string) error {
	stock, err := args.roms.build_rom(parsed.mra_xml.Clone(), false)
	if err != nil {
		return err
	}
	header := args.mra_cfg.Header.len
	if len(stock) < header+profile.Program_size {
		return fmt.Errorf("stock MRA image is shorter than the program in the profile")
	}
	stock = stock[header : header+profile.Program_size]
	if fmt.Sprintf("%x", sha256.Sum256(stock)) != profile.Stock_sha256 {
		return fmt.Errorf("stock 68000 program SHA-256 mismatch")
	}
	updated := bytes.Clone(stock)
	if err := profile.apply(updated, filepath.Join(source.Assembly, parsed.machine.Name+".s")); err != nil {
		return err
	}
	entry := ROMPatch{Selectable: Selectable{Setname: parsed.machine.Name}, Altversion: source.Altversion}
	patches := m68k_patch_runs(entry, stock, updated)
	if len(patches) == 0 {
		return fmt.Errorf("68000 patch makes no program changes")
	}
	return write_patch_toml(manifest, patches, fingerprint, nil)
}

func (profile m68kProfile) apply(program []byte, assembly string) error {
	if len(profile.Sections) != 0 {
		if err := profile.assemble(program, assembly); err != nil {
			return err
		}
	}
	for _, edit := range profile.Words {
		if !m68k_word_range(program, edit.Address, len(edit.Values)) {
			return fmt.Errorf("invalid word edit at %#x", edit.Address)
		}
		for index, value := range edit.Values {
			binary.LittleEndian.PutUint16(program[edit.Address+index*2:], value)
		}
	}
	for _, scale := range profile.Scales {
		if !m68k_word_range(program, scale.Start, 1) || !m68k_word_range(program, scale.End, 0) ||
			scale.End <= scale.Start || scale.Stride < 2 || scale.Stride&1 != 0 ||
			scale.Stride > len(program) || scale.Num < 1 || scale.Num > 65535 ||
			scale.Den < 1 || scale.Den > 65535 || scale.Total < 0 || scale.Total > len(program)*65535 {
			return fmt.Errorf("invalid word scale at %#x", scale.Start)
		}
		var source_sum, target_sum int64
		terminated := false
		for address := scale.Start; address < scale.End; address += scale.Stride {
			value := int64(binary.LittleEndian.Uint16(program[address:]))
			if scale.Total > 0 && value == 0 {
				terminated = true
				break
			}
			if scale.Total == 0 {
				source_sum, target_sum = 0, 0
			}
			source_sum += value
			endpoint := (source_sum*int64(scale.Num) + int64(scale.Den)/2) / int64(scale.Den)
			replacement := endpoint - target_sum
			if replacement > 65535 || (scale.Total > 0 && replacement == 0) {
				return fmt.Errorf("scaled word at %#x is out of range", address)
			}
			binary.LittleEndian.PutUint16(program[address:], uint16(replacement))
			target_sum = endpoint
		}
		if scale.Total > 0 && (!terminated || source_sum != int64(scale.Total)) {
			return fmt.Errorf("unexpected timed input stream at %#x", scale.Start)
		}
	}
	return nil
}

func m68k_word_range(program []byte, address, words int) bool {
	return address >= 0 && address <= len(program) && address&1 == 0 && words <= (len(program)-address)/2
}

func (profile m68kProfile) assemble(program []byte, assembly string) error {
	dir, err := os.MkdirTemp("", "jtframe-m68000-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(dir)
	object := filepath.Join(dir, "patch.o")
	root := os.Getenv("JTROOT")
	if _, err := run_m68000(root, "as", "-m68000", "-o", object, assembly); err != nil {
		return err
	}
	elf := filepath.Join(dir, "patch.elf")
	link_args := []string{"-e", "0", "-o", elf, object}
	for _, section := range profile.Sections {
		if section.Name == "" || section.Limit < 2 || section.Limit&1 != 0 ||
			!m68k_word_range(program, section.Address, section.Limit/2) {
			return fmt.Errorf("invalid placement for patch section %s at %#x", section.Name, section.Address)
		}
		link_args = append(link_args, fmt.Sprintf("--section-start=%s=%#x", section.Name, section.Address))
	}
	if _, err := run_m68000(root, "ld", link_args...); err != nil {
		return err
	}
	raw := filepath.Join(dir, "section.bin")
	for _, section := range profile.Sections {
		if _, err := run_m68000(root, "objcopy", "-O", "binary", "--only-section="+section.Name, "--gap-fill=0xff", elf, raw); err != nil {
			return err
		}
		data, err := os.ReadFile(raw)
		if err != nil {
			return err
		}
		if len(data) == 0 || len(data)&1 != 0 || len(data) > section.Limit {
			return fmt.Errorf("invalid patch section %s at %#x", section.Name, section.Address)
		}
		for offset := 0; offset < len(data); offset += 2 {
			address := section.Address + offset
			if binary.LittleEndian.Uint16(program[address:]) != 0xffff {
				return fmt.Errorf("patch section %s overlaps occupied ROM at %#x", section.Name, address)
			}
			binary.LittleEndian.PutUint16(program[address:], binary.BigEndian.Uint16(data[offset:]))
		}
	}
	return nil
}

func m68k_patch_runs(entry ROMPatch, stock, updated []byte) []ROMPatch {
	var patches []ROMPatch
	for address := 0; address < len(stock); {
		if stock[address] == updated[address] {
			address++
			continue
		}
		patch := entry
		patch.Offset = address
		var data strings.Builder
		for address < len(stock) && stock[address] != updated[address] {
			fmt.Fprintf(&data, "%02X ", updated[address])
			address++
		}
		patch.Data = strings.TrimSpace(data.String())
		patches = append(patches, patch)
	}
	return patches
}
