/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"archive/zip"
	"crypto/sha1"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
	"jotego/jtframe/mra/cps2crypt"
	. "jotego/jtframe/xmlnode"
)

const (
	cps2_score_base = 0x500000
	cps2_score_size = 0x1000
	cps2_jump_size  = 6
)

type cps2Edit struct {
	Address      *int
	Sha256, Data string
}

type cps2Hook struct {
	Address        *int
	Sha256, Symbol string
}

type cps2Profile struct {
	Fingerprint  string
	Hooks        []cps2Hook
	Eeprom       []int
	Eeprom_edits []cps2Edit
}

// Native settings commands that use the standard six-word 93C46 sequence.
var cps2_eeprom_edits = [...]cps2Edit{
	{Sha256: "3be90d393f91241448d7dceadad32d91c1c94f307805937b46ed01ea669c17c3", Data: "1800"},
	{Sha256: "44c808fd166dbb8961fb795587e5ee0082f8a2dc781ff06a3f02223dcc06a7da", Data: "1300"},
	{Sha256: "32444d1ca2314b6449d98ed53575e1d1dca3e826e1d622fee4502e355a21dd85", Data: "1c00"},
	{Sha256: "dd1e2826c0124a6d4f7397a5a71f633928926c0608b62fb9e615ba778acc39ff", Data: "1400"},
	{Sha256: "c87479cd656e7e3ad6bd8db402e8027df454b2b0c42ff29e093458beb98a23d4", Data: "000d"},
	{Sha256: "e70f09c0b5b444220a31ee04aecfe8efcc470bf0aa2b8ed0a32a12411bce09ad", Data: "e549"},
}

var cps2_serial_symbols = [...]string{
	"score_serial_defaults", "score_serial_backend", "score_serial_save",
	"score_serial_restore", "score_ee_read_word", "score_ee_write_word",
}

type cps2Layout struct {
	archive     string
	key         MameROM
	program     []MameROM
	size        int
	fingerprint string
}

type cps2EditSpan struct {
	start, end int
}

type cps2Job struct {
	source   patchSource
	setname  string
	profile  cps2Profile
	layout   cps2Layout
	rom_path string
	stock    []byte
	key      [20]byte
	code     []byte
	symbols  map[string]int
	patches  []ROMPatch
	edited   []cps2EditSpan
	err      error
}

func prepare_cps2_jobs(source patchSource, rom_path string, machines []ParsedMachine) ([]*cps2Job, error) {
	var jobs []*cps2Job
	for _, parsed := range machines {
		if parsed.err != nil || parsed.mra_xml == nil {
			continue
		}
		setname := parsed.machine.Name
		path := filepath.Join(source.Profiles, setname+".toml")
		file, err := os.Open(path)
		if os.IsNotExist(err) {
			continue
		}
		if err != nil {
			return nil, err
		}
		job := &cps2Job{source: source, setname: setname, rom_path: rom_path}
		err = decode_toml(file, &job.profile)
		file.Close()
		if err == nil {
			err = job.validate_profile(parsed)
		}
		if err != nil {
			return nil, fmt.Errorf("%s: %w", path, err)
		}
		jobs = append(jobs, job)
	}
	return jobs, nil
}

func generate_cps2_patches(jobs []*cps2Job) error {
	input := make(chan *cps2Job, len(jobs))
	for _, job := range jobs {
		input <- job
	}
	close(input)
	unpacked := patch_stage(input, 2, func(job *cps2Job) { job.err = job.unpack() })
	assembled := patch_stage(unpacked, 1, func(job *cps2Job) {
		if job.err == nil {
			job.code, job.symbols, job.err = job.assemble()
		}
	})
	results := patch_stage(assembled, 1, func(job *cps2Job) {
		if job.err == nil {
			job.err = job.make_patches()
		}
		job.stock, job.symbols = nil, nil
		clear(job.key[:])
	})
	for range results {
	}
	for _, job := range jobs {
		if job.err != nil {
			return fmt.Errorf("%s: %w", job.setname, job.err)
		}
	}
	return nil
}

func (job *cps2Job) validate_profile(parsed ParsedMachine) error {
	layout, err := cps2_rom_layout(parsed)
	if err != nil {
		return err
	}
	job.layout = layout
	p := job.profile
	if p.Fingerprint != layout.fingerprint {
		return fmt.Errorf("stock CPS2 program or key fingerprint has changed")
	}
	standard := len(p.Eeprom) == len(cps2_eeprom_edits) && len(p.Eeprom_edits) == 0
	custom := len(p.Eeprom) == 0 && len(p.Eeprom_edits) != 0
	if len(p.Hooks) == 0 || (!standard && !custom) {
		return fmt.Errorf("expected hooks and exactly one EEPROM edit list")
	}
	return job.source.validate_variant(parsed.mra_xml)
}

func cps2_rom_layout(parsed ParsedMachine) (cps2Layout, error) {
	var layout cps2Layout
	rom := rom_by_index(parsed.mra_xml, "0")
	if rom == nil {
		return layout, fmt.Errorf("stock MRA is missing ROM 0")
	}
	layout.archive, _, _ = strings.Cut(rom.GetAttr("zip"), "|")
	if layout.archive == "" {
		return layout, fmt.Errorf("stock MRA has no program ZIP")
	}
	for _, part := range parsed.machine.Rom {
		switch part.Region {
		case "key":
			if layout.key.Name != "" || part.Size != 20 {
				return layout, fmt.Errorf("expected one 20-byte CPS2 key")
			}
			layout.key = part
		case "maincpu":
			offset, err := strconv.ParseUint(part.Offset_str, 16, 24)
			if err != nil {
				return layout, fmt.Errorf("invalid offset for %s", part.Name)
			}
			part.Offset = int(offset)
			layout.program = append(layout.program, part)
		}
	}
	slices.SortFunc(layout.program, func(a, b MameROM) int { return a.Offset - b.Offset })
	const lead = 3
	children := rom.GetChildren()
	parts := make([]*XMLNode, 0, len(layout.program)+lead)
	for _, node := range children {
		if node.IsComment() {
			continue
		}
		if len(parts) == cap(parts) {
			break
		}
		if node.GetName() != "part" || node.GetAttr("map") != "" || node.GetAttr("length") != "" ||
			node.GetAttr("offset") != "" || node.GetAttr("repeat") != "" || len(node.GetChildren()) != 0 {
			return layout, fmt.Errorf("stock MRA header, key and maincpu must use direct contiguous parts")
		}
		parts = append(parts, node)
	}
	if len(layout.program) == 0 || len(parts) != len(layout.program)+lead || len(rawdata2bytes(parts[0].GetText())) != 44 ||
		len(rawdata2bytes(parts[2].GetText())) != macros.HEADER_BLOCK ||
		layout.key.Name == "" || !cps2_matching_part(parts[1], layout.key) {
		return layout, fmt.Errorf("stock MRA header, key or JTFRAME block mismatch")
	}
	digest := sha256.New()
	fmt.Fprintf(digest, "key %s\n", layout.key.Sha1)
	for i, part := range layout.program {
		if part.Offset != layout.size || part.Size <= 0 || part.Size&1 != 0 || part.Size > 0x400000-layout.size ||
			!cps2_matching_part(parts[i+lead], part) {
			return layout, fmt.Errorf("stock MRA maincpu part %d layout mismatch", i)
		}
		fmt.Fprintf(digest, "%06x %06x %s\n", part.Offset, part.Size, part.Sha1)
		layout.size += part.Size
	}
	layout.fingerprint = hex.EncodeToString(digest.Sum(nil))
	return layout, nil
}

func cps2_matching_part(node *XMLNode, part MameROM) bool {
	sha, err := hex.DecodeString(part.Sha1)
	return err == nil && len(sha) == sha1.Size && node.GetAttr("name") == part.Name && node.GetAttr("crc") == part.Crc
}

func (job *cps2Job) unpack() error {
	layout := job.layout
	name := layout.archive
	archive, err := zip.OpenReader(filepath.Join(job.rom_path, name))
	if err != nil {
		return fmt.Errorf("open local MAME archive %s: %w", name, err)
	}
	defer archive.Close()
	files := make(map[string]*zip.File)
	for _, entry := range archive.File {
		name := filepath.Base(entry.Name)
		if _, exists := files[name]; exists {
			files[name] = nil
		} else {
			files[name] = entry
		}
	}
	job.stock = make([]byte, layout.size)
	for _, part := range layout.program {
		data, err := read_cps2_part(files[part.Name], part.Size, part.Crc, part.Sha1)
		if err != nil {
			return fmt.Errorf("verify ROM member %s: %w", part.Name, err)
		}
		for i := 0; i < len(data); i += 2 {
			job.stock[part.Offset+i], job.stock[part.Offset+i+1] = data[i+1], data[i]
		}
	}
	key, err := read_cps2_part(files[layout.key.Name], len(job.key), layout.key.Crc, layout.key.Sha1)
	if err != nil {
		return fmt.Errorf("verify key %s: %w", layout.key.Name, err)
	}
	copy(job.key[:], key)
	return nil
}

func read_cps2_part(file *zip.File, size int, crc, sha string) ([]byte, error) {
	if file == nil {
		return nil, fmt.Errorf("missing or ambiguous member")
	}
	if file.UncompressedSize64 != uint64(size) || fmt.Sprintf("%08x", file.CRC32) != crc {
		return nil, fmt.Errorf("size or CRC mismatch")
	}
	reader, err := file.Open()
	if err != nil {
		return nil, err
	}
	defer reader.Close()
	data, err := io.ReadAll(io.LimitReader(reader, int64(size)+1))
	if err != nil {
		return nil, err
	}
	if len(data) != size || fmt.Sprintf("%x", sha1.Sum(data)) != sha {
		return nil, fmt.Errorf("length or SHA-1 mismatch")
	}
	return data, nil
}

func (job *cps2Job) assemble() ([]byte, map[string]int, error) {
	dir, err := common.MkdirTemp("jtframe-m68000-")
	if err != nil {
		return nil, nil, err
	}
	defer os.RemoveAll(dir)
	obj := filepath.Join(dir, "patch.o")
	elf := filepath.Join(dir, "patch.elf")
	bin := filepath.Join(dir, "patch.bin")
	source := filepath.Join(job.source.Assembly, job.setname+".s")
	root := os.Getenv("JTROOT")
	args := []string{"-m68000", "--register-prefix-optional", "-o", obj, source}
	if _, err := run_m68000(root, "as", args...); err != nil {
		return nil, nil, err
	}
	if _, err := run_m68000(root, "ld", "-Ttext", fmt.Sprintf("%#x", cps2_score_base), "-e", "0", "-o", elf, obj); err != nil {
		return nil, nil, err
	}
	if _, err := run_m68000(root, "objcopy", "-O", "binary", "--only-section=.text", elf, bin); err != nil {
		return nil, nil, err
	}
	table, err := run_m68000(root, "nm", "-n", elf)
	if err != nil {
		return nil, nil, err
	}
	symbols := make(map[string]int)
	for line := range strings.SplitSeq(string(table), "\n") {
		fields := strings.Fields(line)
		if len(fields) == 3 {
			if address, err := strconv.ParseUint(fields[0], 16, 32); err == nil {
				symbols[fields[2]] = int(address)
			}
		}
	}
	code, err := os.ReadFile(bin)
	if err != nil {
		return nil, nil, err
	}
	if len(code) == 0 || len(code)&1 != 0 || len(code) > cps2_score_size {
		return nil, nil, fmt.Errorf("invalid CPS2 score PROM size %d", len(code))
	}
	if _, found := symbols["score_parallel_backend"]; found || symbols["score_serial_backend"] != symbols["score_ee_read_word"] {
		return nil, nil, fmt.Errorf("invalid score backend")
	}
	for _, name := range cps2_serial_symbols {
		if _, err := cps2_entry_address(code, symbols, name); err != nil {
			return nil, nil, err
		}
	}
	return code, symbols, nil
}

func run_m68000(root, tool string, args ...string) ([]byte, error) {
	name := "m68k-linux-gnu-" + tool
	cmd := exec.Command(name, args...)
	cmd.Dir = root
	output, err := cmd.CombinedOutput()
	if err != nil {
		return nil, fmt.Errorf("%s: %w\n%s", name, err, output)
	}
	return output, nil
}

func cps2_entry_address(code []byte, symbols map[string]int, name string) (int, error) {
	address := symbols[name]
	if address&1 != 0 || address < cps2_score_base || address >= cps2_score_base+len(code) {
		return 0, fmt.Errorf("entry symbol %s is outside the assembled score PROM", name)
	}
	return address, nil
}

func (job *cps2Job) make_patches() error {
	cipher := cps2crypt.New(job.key)
	edits := job.profile.Eeprom_edits
	for i, address := range job.profile.Eeprom {
		edit := cps2_eeprom_edits[i]
		edit.Address = &address
		edits = append(edits, edit)
	}
	for _, edit := range edits {
		data, err := hex.DecodeString(edit.Data)
		if err != nil || len(data) == 0 {
			return fmt.Errorf("invalid native EEPROM replacement")
		}
		if err := job.verify_edit(&cipher, edit.Address, edit.Sha256, data); err != nil {
			return err
		}
	}
	for _, hook := range job.profile.Hooks {
		target, err := cps2_entry_address(job.code, job.symbols, hook.Symbol)
		if err != nil {
			return err
		}
		data := [cps2_jump_size]byte{0x4e, 0xf9}
		binary.BigEndian.PutUint32(data[2:], uint32(target))
		if err := job.verify_edit(&cipher, hook.Address, hook.Sha256, data[:]); err != nil {
			return err
		}
	}

	slices.SortFunc(job.patches, func(a, b ROMPatch) int { return a.Offset - b.Offset })
	return nil
}

func (job *cps2Job) verify_edit(cipher *cps2crypt.Cipher, address *int, digest string, data []byte) error {
	if address == nil {
		return fmt.Errorf("missing edit address")
	}
	raw := cps2_slice(job.stock, *address, len(data))
	if raw == nil || *address&1 != 0 || len(data)&1 != 0 {
		return fmt.Errorf("invalid edit at %#x", *address)
	}
	span := cps2EditSpan{start: *address, end: *address + len(data)}
	for _, previous := range job.edited {
		if span.start < previous.end && previous.start < span.end {
			return fmt.Errorf("overlapping CPS2 edit at %#x", span.start)
		}
	}
	job.edited = append(job.edited, span)
	plain := make([]byte, len(raw))
	for i := 0; i < len(raw); i += 2 {
		word := cipher.Decrypt(binary.BigEndian.Uint16(raw[i:]), *address+i)
		binary.BigEndian.PutUint16(plain[i:], word)
	}
	if !cps2_verify(plain, digest) {
		return fmt.Errorf("opcode hash mismatch at %#x", *address)
	}
	return job.add_patch(cipher, *address, raw, data)
}

func (job *cps2Job) add_patch(cipher *cps2crypt.Cipher, address int, stock, data []byte) error {
	var start int
	encoded := make([]byte, 0, len(data))
	flush := func() {
		if len(encoded) != 0 {
			job.patches = append(job.patches, ROMPatch{
				Setname:    job.setname,
				Altversion: job.source.Altversion,
				Offset:     start,
				Data:       strings.TrimSpace(hexdump(encoded, 16)),
			})
			encoded = encoded[:0]
		}
	}
	for i := 0; i < len(data); i += 2 {
		word := binary.BigEndian.Uint16(data[i:])
		encrypted := cipher.Encrypt(word, address+i)
		if cipher.Decrypt(encrypted, address+i) != word {
			return fmt.Errorf("cipher round trip failed at %#x", address+i)
		}
		// ROM0 stores the ROM_LOAD16_WORD_SWAP source order. Compare
		// each byte in that order so unchanged bytes stay out of TOML.
		word_bytes := [2]byte{byte(encrypted), byte(encrypted >> 8)}
		for j, value := range word_bytes {
			if value == stock[i+1-j] {
				flush()
				continue
			}
			if len(encoded) == 0 {
				start = address + i + j
			}
			encoded = append(encoded, value)
		}
	}
	flush()
	return nil
}

func cps2_slice(stock []byte, address, size int) []byte {
	if address < 0 || size <= 0 || address > len(stock) || size > len(stock)-address {
		return nil
	}
	return stock[address : address+size]
}

func cps2_verify(data []byte, digest string) bool {
	return data != nil && fmt.Sprintf("%x", sha256.Sum256(data)) == digest
}
