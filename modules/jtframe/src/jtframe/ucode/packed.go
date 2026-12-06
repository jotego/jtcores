/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-11-2026 */

package ucode

// Sparse step notation and the packed ROM layout

import (
	"fmt"
	"math"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"

	"gopkg.in/yaml.v2"
)

// UcSeq is a list of steps. In YAML it can also be a map of step index to
// tokens, with an optional len key, so idle stretches need no blank lines
type UcSeq []string

func (seq *UcSeq) UnmarshalYAML(unmarshal func(any) error) error {
	var list []string
	if e := unmarshal(&list); e == nil {
		*seq = list
		return nil
	}
	var m yaml.MapSlice // in order, with repeated keys
	if e := unmarshal(&m); e != nil {
		return fmt.Errorf("seq must be a list of steps, or a map of step numbers to tokens")
	}
	steps := make(map[int]string)
	length, last := -1, -1
	for _, item := range m {
		key, val := item.Key, item.Value
		if s, ok := key.(string); ok && s == "len" {
			n, ok := val.(int)
			if !ok || n < 1 {
				return fmt.Errorf("seq: len must be a positive integer")
			}
			length = n
			continue
		}
		k, ok := key.(int)
		if !ok || k < 0 {
			return fmt.Errorf("seq: %v is not a step number", key)
		}
		if _, dup := steps[k]; dup {
			return fmt.Errorf("seq: step %d appears twice", k)
		}
		tokens, e := seq_tokens(val)
		if e != nil {
			return fmt.Errorf("seq step %d: %w", k, e)
		}
		steps[k] = tokens
		last = max(last, k)
	}
	if length < 0 {
		length = last + 1
	}
	if last >= length {
		return fmt.Errorf("seq: step %d is beyond len %d", last, length)
	}
	*seq = make([]string, length)
	for k, v := range steps {
		(*seq)[k] = v
	}
	return nil
}

func seq_tokens(val any) (string, error) {
	switch v := val.(type) {
	case nil:
		return "", nil
	case bool:
		return "", fmt.Errorf("%v reads as a YAML boolean: quote it", v)
	case string:
		return v, nil
	case int:
		return strconv.Itoa(v), nil
	case []any:
		parts := make([]string, 0, len(v))
		for _, each := range v {
			if _, ok := each.(bool); ok {
				return "", fmt.Errorf("%v reads as a YAML boolean: quote it", each)
			}
			parts = append(parts, fmt.Sprint(each))
		}
		return strings.Join(parts, ", "), nil
	}
	return "", fmt.Errorf("tokens must be a string or a list")
}

type packing struct {
	code  []string    // packed words
	base  map[int]int // entry -> first word
	names map[int]string
}

func (desc *UcDesc) is_packed() bool { return strings.EqualFold(desc.Cfg.Layout, "packed") }

func (desc *UcDesc) check_layout() error {
	l := desc.Cfg.Layout
	if l != "" && !strings.EqualFold(l, "packed") && !strings.EqualFold(l, "entries") {
		return fmt.Errorf("config.layout must be packed or entries")
	}
	if !desc.is_packed() {
		return nil
	}
	if !desc.Cfg.Strict {
		return fmt.Errorf("layout packed needs strict: true, so that no path can run into the next block")
	}
	for _, op := range desc.Ops {
		if op.Match == "" {
			return fmt.Errorf("layout packed: OP %s needs a match pattern", op.Name)
		}
	}
	return nil
}

// pack keeps only the steps that each op entry and procedure uses, one after
// the other in entry order. The bus_error procedure is stored once
func (desc *UcDesc) pack(code []string) {
	elen := desc.Cfg.EntryLen
	pk := &packing{base: make(map[int]int), names: make(map[int]string)}
	used := make(map[int]string)
	for _, op := range desc.Ops {
		if k, _ := find_chunk(op.Name, desc); k >= 0 {
			used[op.Op] = op.Name
		}
	}
	for _, ch := range desc.Chunks {
		if ch.Name == "" {
			continue
		}
		start := ch.Start
		if start < 0 && strings.EqualFold(ch.Name, desc.Cfg.BusError) {
			start = desc.berr_entry
		}
		if start >= 0 {
			used[start] = ch.Name
		}
	}
	entries := make([]int, 0, len(used))
	for k := range used {
		entries = append(entries, k)
	}
	sort.Ints(entries)
	for _, entry := range entries {
		n := 0
		for k := range elen {
			if strings.TrimSpace(code[entry*elen+k]) != "" {
				n = k + 1
			}
		}
		pk.base[entry] = len(pk.code)
		pk.names[len(pk.code)] = used[entry]
		pk.code = append(pk.code, code[entry*elen:entry*elen+max(n, 1)]...)
	}
	desc.pk = pk
}

// ua is the microcode address of an entry, packed or not
func (desc *UcDesc) ua(entry int) int {
	if desc.pk != nil {
		return desc.pk.base[entry]
	}
	return entry * desc.Cfg.EntryLen
}

// seqa gives the entry addresses of the procedures and the width to print them
func (desc *UcDesc) seqa() (map[string]int, int) {
	m := make(map[string]int)
	for _, ch := range desc.Chunks {
		if ch.Name == "" {
			continue
		}
		start := ch.Start
		if desc.pk != nil && start < 0 && strings.EqualFold(ch.Name, desc.Cfg.BusError) {
			start = desc.berr_entry
		}
		if start < 0 {
			continue
		}
		m[ch.Name] = desc.ua(start)
	}
	if desc.pk != nil {
		return m, desc.rom_aw(len(desc.pk.code))
	}
	if desc.Cfg.RomAw > 0 {
		return m, desc.Cfg.RomAw
	}
	return m, int(math.Ceil(math.Log2(float64(desc.Cfg.EntryLen * desc.Cfg.Entries))))
}

func (desc *UcDesc) dump_packed_list(fname string) error {
	var s strings.Builder
	w := (clog2(len(desc.pk.code)) + 3) / 4
	for k, line := range desc.pk.code {
		txt := fmt.Sprintf("%0*X\t%s", w, k, line)
		if name, f := desc.pk.names[k]; f {
			txt = fmt.Sprintf("%-48s; %s", txt, name)
		}
		s.WriteString(txt + "\n")
	}
	return os.WriteFile(fname+".lst", []byte(s.String()), 0644)
}

// ua_text prints an entry address for the generated Verilog
func (desc *UcDesc) ua_text(entry, aw int) string {
	if desc.pk != nil {
		return fmt.Sprintf("%d'h%X", aw, desc.ua(entry))
	}
	return fmt.Sprintf("%d'h%X*%d'd%d", aw, entry, aw, desc.Cfg.EntryLen)
}

// jsr_chunks are the procedures for the jsr case. In packed mode their Start
// holds the packed address
func (desc *UcDesc) jsr_chunks() []UcChunk {
	if desc.pk == nil {
		return desc.Chunks
	}
	all := make([]UcChunk, len(desc.Chunks))
	copy(all, desc.Chunks)
	for k := range all {
		start := all[k].Start
		if start < 0 && strings.EqualFold(all[k].Name, desc.Cfg.BusError) {
			start = desc.berr_entry
		}
		if start >= 0 {
			all[k].Start = desc.ua(start)
		}
	}
	return all
}

// rom_aw is the microcode address width: config.rom_aw, or the smallest one
// that holds the words
func (desc *UcDesc) rom_aw(words int) int {
	if desc.Cfg.RomAw > 0 {
		return desc.Cfg.RomAw
	}
	return clog2(words)
}

func (desc *UcDesc) check_rom_aw(words int) error {
	if aw := desc.Cfg.RomAw; aw > 0 && words > 1<<aw {
		return fmt.Errorf("The microcode needs %d words, more than rom_aw (%d bits) holds", words, aw)
	}
	return nil
}

// packed_defaults fills entry_len, entries and auto, which only shape the
// internal layout in packed mode
func (desc *UcDesc) packed_defaults() {
	cfg := &desc.Cfg
	if cfg.EntryLen <= 0 {
		for _, ch := range desc.Chunks {
			cfg.EntryLen = max(cfg.EntryLen, len(ch.Seq))
		}
		cfg.EntryLen = max(cfg.EntryLen, 1)
	}
	if cfg.Entries <= 0 {
		blocks := len(desc.Ops) + 1 // one more for the bus_error copy
		for _, ch := range desc.Chunks {
			if ch.Name == "" {
				continue
			}
			n := 1
			for _, r := range ch.Range {
				n *= max(len(r.Values), 1)
			}
			blocks += n
		}
		cfg.Entries = 1 << clog2(blocks+1)
	}
	if cfg.Auto.Max <= cfg.Auto.Min {
		cfg.Auto.Min, cfg.Auto.Max = 0, cfg.Entries-1
	}
}

// cfg_prefix turns the output name into a macro prefix
func cfg_prefix(fname string) string {
	base := strings.ToUpper(filepath.Base(fname))
	var b strings.Builder
	for _, c := range base {
		if (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') {
			b.WriteRune(c)
		} else {
			b.WriteRune('_')
		}
	}
	p := b.String()
	if p == "" || (p[0] >= '0' && p[0] <= '9') {
		p = "UC" + p
	}
	return p
}

// dump_cfg_vh writes `define values that module headers can use as parameter
// defaults, before _dec.vh can be included
func (desc *UcDesc) dump_cfg_vh(fname string, params []UcParam, words int) error {
	p := cfg_prefix(fname)
	last := params[len(params)-1]
	var s strings.Builder
	fmt.Fprintf(&s, "// Generated by jtframe ucode. Do not edit\n`ifndef %s_CFG_VH\n`define %s_CFG_VH\n", p, p)
	def := func(name string, v int) { fmt.Fprintf(&s, "`define %s_%s %d\n", p, name, v) }
	def("UCODE_AW", desc.rom_aw(words))
	def("UCODE_DW", last.Pos+last.Bw)
	def("UCODE_WORDS", words)
	def("JSR_DEPTH", desc.jsr_depth())
	if desc.dec != nil && desc.dec.width > 0 {
		def("IR_W", desc.dec.width)
	}
	if len(desc.Cfg.Conds) > 0 {
		def("NCOND", len(desc.Cfg.Conds))
	}
	if desc.dict != nil {
		def("UCODE_IW", desc.dict.iw)
		def("UCODE_NDICT", len(desc.dict.words))
	}
	s.WriteString("`endif\n")
	return os.WriteFile(fname+"_cfg.vh", []byte(s.String()), 0644)
}

// dictionary keeps every distinct control word once. The ROM then holds
// indices, and <name>_dict turns an index back into the control word
type dictionary struct {
	words []uint64 // index 0 is the all-idle word
	index []int    // one per ROM word
	iw    int
}

func (desc *UcDesc) is_dict() bool { return strings.EqualFold(desc.Cfg.Rom, "dict") }

func make_dict(code []string, params []UcParam) (*dictionary, error) {
	d := &dictionary{words: []uint64{0}}
	seen := map[uint64]int{0: 0}
	for _, line := range code {
		w, e := encode(line, params)
		if e != nil {
			return nil, e
		}
		k, f := seen[w]
		if !f {
			k = len(d.words)
			seen[w] = k
			d.words = append(d.words, w)
		}
		d.index = append(d.index, k)
	}
	d.iw = clog2(len(d.words))
	return d, nil
}

func dict_func(fname string) string { return strings.ToLower(cfg_prefix(fname)) + "_dict" }

func (d *dictionary) dump(fname string, dw int) error {
	f, e := os.Create(fname + ".uc")
	if e != nil {
		return e
	}
	for _, k := range d.index {
		fmt.Fprintf(f, "%0*b\n", d.iw, k)
	}
	f.Close()
	var s strings.Builder
	fn := dict_func(fname)
	s.WriteString("// Generated by jtframe ucode. Do not edit\n")
	fmt.Fprintf(&s, "// %d distinct control words. The ROM holds %d-bit indices\n", len(d.words), d.iw)
	fmt.Fprintf(&s, "function [%d:0] %s(input [%d:0] dict_idx);\n    case(dict_idx)\n", dw-1, fn, d.iw-1)
	for k, w := range d.words {
		fmt.Fprintf(&s, "        %d'd%d: %s = %d'b%0*b;\n", d.iw, k, fn, dw, dw, w)
	}
	fmt.Fprintf(&s, "        default: %s = %d'd0;\n    endcase\nendfunction\n", fn, dw)
	return os.WriteFile(fname+"_dict.vh", []byte(s.String()), 0644)
}

func (d *dictionary) summary() string {
	return fmt.Sprintf("ucode dictionary: %d distinct words, %d-bit indices for %d ROM words", len(d.words), d.iw, len(d.index))
}
