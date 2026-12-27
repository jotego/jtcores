/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-11-2026 */

package ucode

// Pattern decode and dynamic addressing-mode selection.
// Ops with a match pattern get their entries assigned automatically, and a
// casez function that maps the instruction word to the entry is generated.

import (
	"fmt"
	"html/template"
	"math"
	"math/bits"
	"os"
	"sort"
	"strconv"
	"strings"
)

type UcDecodeCfg struct {
	Func      string `yaml:"func"`      // generated decode function name (default ucode_entry)
	Ir        string `yaml:"ir"`        // instruction word signal used by dynamic jumps (default ir)
	Default   string `yaml:"default"`   // procedure for unmatched words (default: bus_error)
	Exclusive bool   `yaml:"exclusive"` // reject every overlap, even a more specific pattern
}

type UcModeRule struct {
	Mode  string `yaml:"mode"`
	Match string `yaml:"match"`
}

// A mode selector picks an addressing mode from the instruction word.
// The first matching rule wins.
type UcModeSel struct {
	Name string       `yaml:"name"`
	Sel  []UcModeRule `yaml:"sel"`
}

// A dynamic jump is used as <name>_jsr in the microcode. It calls the
// procedure assigned to the mode that the selector picks at run time.
type UcJump struct {
	Name  string            `yaml:"name"`
	Modes string            `yaml:"modes"` // mode selector name
	Procs map[string]string `yaml:"procs"` // mode -> procedure
}

type UcDynJsr struct {
	Name, Func, Ir string
}

type pattern struct {
	text      string
	care, val uint64
	width     int
}

type mode_rule struct {
	mode int
	pat  *pattern
}

type mode_sel struct {
	name  string
	modes []string
	rules []mode_rule
}

type decoder struct {
	width   int
	ops     []int // pattern ops, casez order (most specific first)
	sels    []*mode_sel
	mode_of map[string]*mode_sel
	jumps   map[string]*UcJump // upper-case name
	table   []int              // op index for each instruction word. nil if too wide
}

const max_table_width = 20

func parse_pattern(s string) (*pattern, error) {
	p := &pattern{}
	for _, c := range s {
		switch c {
		case '_', ' ':
			continue
		case '0', '1', '-', 'x', 'X', '?':
		default:
			return nil, fmt.Errorf("Bad character '%c' in pattern %q. Use 0, 1 or -", c, s)
		}
		p.care <<= 1
		p.val <<= 1
		if c == '0' || c == '1' {
			p.care |= 1
		}
		if c == '1' {
			p.val |= 1
		}
		p.width++
		if c == '0' || c == '1' {
			p.text += string(c)
		} else {
			p.text += "-"
		}
	}
	if p.width == 0 || p.width > 64 {
		return nil, fmt.Errorf("Pattern %q must have between 1 and 64 bits", s)
	}
	return p, nil
}

func (p *pattern) matches(w uint64) bool { return w&p.care == p.val }

func (p *pattern) overlaps(o *pattern) bool {
	common := p.care & o.care
	return p.val&common == o.val&common
}

// covers is true when every word matched by o is matched by p
func (p *pattern) covers(o *pattern) bool {
	return p.care&o.care == p.care && o.val&p.care == p.val
}

func (p *pattern) fixed() int { return bits.OnesCount64(p.care) }

func (p *pattern) casez() string {
	return fmt.Sprintf("%d'b%s", p.width, strings.ReplaceAll(p.text, "-", "?"))
}

func (desc *UcDesc) uses_decoder() bool {
	if len(desc.Cfg.Modes) > 0 || len(desc.Cfg.Jumps) > 0 {
		return true
	}
	for _, op := range desc.Ops {
		if op.Match != "" {
			return true
		}
	}
	return false
}

// assign_patterns runs before check_duplicated. Pattern ops take free
// entries, so the rest of the tool sees them as ordinary ops.
func (desc *UcDesc) assign_patterns(verbose bool) error {
	if !desc.uses_decoder() {
		return nil
	}
	dec := &decoder{mode_of: make(map[string]*mode_sel), jumps: make(map[string]*UcJump)}
	desc.dec = dec
	e := dec.parse_modes(desc)
	if e != nil {
		return e
	}
	for k := range desc.Ops {
		op := &desc.Ops[k]
		if op.Match == "" {
			continue
		}
		if op.Op != 0 || op.Mask != 0 {
			return fmt.Errorf("OP %s sets both match and op/mask. Use only one", op.Name)
		}
		p, e := parse_pattern(op.Match)
		if e != nil {
			return fmt.Errorf("OP %s: %w", op.Name, e)
		}
		if e = dec.set_width(p, op.Name); e != nil {
			return e
		}
		op.pat = p
		dec.ops = append(dec.ops, k)
	}
	if len(dec.ops) > 0 && desc.Cfg.Entries&(desc.Cfg.Entries-1) != 0 {
		return fmt.Errorf("Pattern decode requires config.entries to be a power of two (%d)", desc.Cfg.Entries)
	}
	if e = desc.check_overlaps(); e != nil {
		return e
	}
	if e = desc.place_patterns(verbose); e != nil {
		return e
	}
	sort.SliceStable(dec.ops, func(i, j int) bool {
		return desc.Ops[dec.ops[i]].pat.fixed() > desc.Ops[dec.ops[j]].pat.fixed()
	})
	dec.make_table(desc)
	return nil
}

func (dec *decoder) set_width(p *pattern, who string) error {
	if dec.width == 0 {
		dec.width = p.width
	}
	if p.width != dec.width {
		return fmt.Errorf("Pattern %s for %s has %d bits, but others have %d", p.text, who, p.width, dec.width)
	}
	return nil
}

func (dec *decoder) parse_modes(desc *UcDesc) error {
	seen := make(map[string]bool)
	for _, cfg := range desc.Cfg.Modes {
		if cfg.Name == "" || len(cfg.Sel) == 0 {
			return fmt.Errorf("Each mode selector needs a name and a sel list")
		}
		ms := &mode_sel{name: strings.ToLower(cfg.Name)}
		for _, r := range cfg.Sel {
			mode := strings.ToLower(r.Mode)
			p, e := parse_pattern(r.Match)
			if e != nil {
				return fmt.Errorf("Mode %s: %w", mode, e)
			}
			if e = dec.set_width(p, "mode "+mode); e != nil {
				return e
			}
			idx := -1
			for k, each := range ms.modes {
				if each == mode {
					idx = k
				}
			}
			if idx < 0 {
				if seen[mode] {
					return fmt.Errorf("Mode %s is used by more than one selector", mode)
				}
				seen[mode] = true
				idx = len(ms.modes)
				ms.modes = append(ms.modes, mode)
				dec.mode_of[mode] = ms
			}
			ms.rules = append(ms.rules, mode_rule{mode: idx, pat: p})
		}
		dec.sels = append(dec.sels, ms)
	}
	for k := range desc.Cfg.Jumps {
		j := &desc.Cfg.Jumps[k]
		name := strings.ToUpper(j.Name)
		if name == "" || name == "RET" || strings.Contains(name, "_") {
			return fmt.Errorf("Invalid dynamic jump name %q", j.Name)
		}
		if dec.find_sel(j.Modes) == nil {
			return fmt.Errorf("Dynamic jump %s uses an unknown mode selector %q", j.Name, j.Modes)
		}
		lower := make(map[string]string)
		for m, p := range j.Procs {
			m = strings.ToLower(m)
			if dec.mode_of[m] != dec.find_sel(j.Modes) {
				return fmt.Errorf("Dynamic jump %s: mode %s does not belong to selector %s", j.Name, m, j.Modes)
			}
			lower[m] = p
		}
		j.Procs = lower
		dec.jumps[name] = j
	}
	return nil
}

func (dec *decoder) find_sel(name string) *mode_sel {
	for _, each := range dec.sels {
		if each.name == strings.ToLower(name) {
			return each
		}
	}
	return nil
}

// sel returns the mode index for the word, or -1
func (ms *mode_sel) sel(w uint64) int {
	for _, r := range ms.rules {
		if r.pat.matches(w) {
			return r.mode
		}
	}
	return -1
}

func (desc *UcDesc) check_overlaps() error {
	ops := desc.dec.ops
	for i := range ops {
		a := &desc.Ops[ops[i]]
		for j := i + 1; j < len(ops); j++ {
			b := &desc.Ops[ops[j]]
			if !a.pat.overlaps(b.pat) {
				continue
			}
			nested := (a.pat.covers(b.pat) || b.pat.covers(a.pat)) && a.pat.care != b.pat.care
			if nested && !desc.Cfg.Decode.Exclusive {
				if desc.opts.Verbose {
					fmt.Printf("%s is resolved by specificity against %s\n", a.Id(), b.Id())
				}
				continue
			}
			return fmt.Errorf("Ambiguous decode: %s overlaps %s", a.Id(), b.Id())
		}
	}
	return nil
}

// place_patterns gives each pattern op the first entry that no fixed op or
// procedure uses
func (desc *UcDesc) place_patterns(verbose bool) error {
	entries := desc.Cfg.Entries
	used := make([]bool, entries)
	for _, op := range desc.Ops {
		if op.Match != "" {
			continue
		}
		if op.Mask == 0 || op.Mask >= entries {
			op.Mask = entries - 1
		}
		range_mask(entries, op, func(m int) {
			if m < entries {
				used[m] = true
			}
		})
	}
	auto := desc.Cfg.Auto.Max > desc.Cfg.Auto.Min
	for _, ch := range desc.Chunks {
		if ch.Name == "" || ch.Start < 0 || ch.Start >= entries {
			continue
		}
		if auto && !ch.NoAuto && ch.Name != desc.Cfg.BusError {
			continue
		}
		used[ch.Start] = true
	}
	next := 0
	for _, k := range desc.dec.ops {
		for next < entries && used[next] {
			next++
		}
		if next >= entries {
			return fmt.Errorf("Run out of entries while placing %s", desc.Ops[k].Id())
		}
		desc.Ops[k].Op = next
		desc.Ops[k].Mask = entries - 1
		used[next] = true
		if verbose {
			fmt.Printf("%s placed at entry %X\n", desc.Ops[k].Id(), next)
		}
	}
	return nil
}

func (dec *decoder) make_table(desc *UcDesc) {
	if dec.width == 0 || dec.width > max_table_width || len(dec.ops) == 0 {
		return
	}
	dec.table = make([]int, 1<<dec.width)
	for w := range dec.table {
		dec.table[w] = -1
		for _, k := range dec.ops {
			if desc.Ops[k].pat.matches(uint64(w)) {
				dec.table[w] = k
				break
			}
		}
	}
}

// reachable_modes lists the modes that words decoding to the op can select.
// "" stands for words that match no mode rule
func (desc *UcDesc) reachable_modes(opk int, ms *mode_sel) (map[string]bool, bool) {
	dec := desc.dec
	if dec == nil || dec.table == nil || desc.Ops[opk].pat == nil {
		return nil, false
	}
	found := make(map[string]bool)
	for w, k := range dec.table {
		if k != opk {
			continue
		}
		m := ms.sel(uint64(w))
		if m < 0 {
			found[""] = true
		} else {
			found[ms.modes[m]] = true
		}
	}
	return found, true
}

func (desc *UcDesc) dyn_jsrs(params []UcParam) []UcDynJsr {
	if desc.dec == nil || len(desc.Cfg.Jumps) == 0 {
		return nil
	}
	var jsr *UcParam
	for k := range params {
		if params[k].Name == "JSR" {
			jsr = &params[k]
		}
	}
	if jsr == nil {
		return nil
	}
	ir := desc.Cfg.Decode.Ir
	if ir == "" {
		ir = "ir"
	}
	all := make([]UcDynJsr, 0, len(desc.Cfg.Jumps))
	for _, j := range desc.Cfg.Jumps {
		name := strings.ToUpper(j.Name)
		for _, v := range jsr.Values {
			if v == name {
				all = append(all, UcDynJsr{Name: name, Func: strings.ToLower(j.Name) + "_ua", Ir: ir})
			}
		}
	}
	return all
}

// default_entry is the entry for words that match no pattern, or -1
func (desc *UcDesc) default_entry() int {
	name := desc.Cfg.Decode.Default
	if name == "" {
		name = desc.Cfg.BusError
	}
	if name == "" {
		return -1
	}
	k := desc.find_proc(name)
	if k < 0 {
		return -1
	}
	if desc.Chunks[k].Start >= 0 {
		return desc.Chunks[k].Start
	}
	if strings.EqualFold(name, desc.Cfg.BusError) {
		return desc.berr_entry
	}
	return -1
}

func clog2(n int) int {
	return int(math.Max(math.Ceil(math.Log2(float64(n))), 1))
}

func (desc *UcDesc) dump_dec_vh(fname string, params []UcParam, lenuc int) error {
	var s strings.Builder
	s.WriteString("// Generated by jtframe ucode. Do not edit\n")
	s.WriteString("// casez items are in priority order: more specific patterns first\n")
	s.WriteString("/* verilator lint_off CASEOVERLAP */\n")
	dec := desc.dec
	aw := desc.rom_aw(lenuc)
	ew := clog2(desc.Cfg.Entries)
	elen := desc.Cfg.EntryLen
	last := params[len(params)-1]
	fmt.Fprintf(&s, "localparam UCODE_WORDS = %d, // microcode words\n", lenuc)
	fmt.Fprintf(&s, "           UCODE_AW = %d, // microcode address bits\n", aw)
	fmt.Fprintf(&s, "           UCODE_DW = %d, // microcode word bits\n", last.Pos+last.Bw)
	fmt.Fprintf(&s, "           JSR_DEPTH = %d; // jsr nesting the microcode needs\n", desc.jsr_depth())
	if desc.dict != nil {
		fmt.Fprintf(&s, "localparam UCODE_NDICT = %d, // distinct control words\n", len(desc.dict.words))
		fmt.Fprintf(&s, "           UCODE_IW = %d; // ROM index bits\n", desc.dict.iw)
	}
	def := desc.default_entry()
	if dec != nil && dec.width > 0 {
		w := dec.width
		fn := desc.Cfg.Decode.Func
		if fn == "" {
			fn = "ucode_entry"
		}
		if len(dec.ops) > 0 && desc.pk != nil {
			fmt.Fprintf(&s, "\n// instruction word to microcode address (packed layout)\n")
			fmt.Fprintf(&s, "function [%d:0] %s_ua(input [%d:0] ir_word);\n    casez(ir_word)\n", aw-1, fn, w-1)
			for _, k := range dec.ops {
				op := &desc.Ops[k]
				fmt.Fprintf(&s, "        %s: %s_ua = %d'h%X; // %s\n", op.pat.casez(), fn, aw, desc.ua(op.Op), op.Name)
			}
			fmt.Fprintf(&s, "        default: %s_ua = %d'h%X;\n    endcase\nendfunction\n", fn, aw, desc.ua(def))
		} else if len(dec.ops) > 0 {
			fmt.Fprintf(&s, "\n// instruction word to microcode entry\n")
			fmt.Fprintf(&s, "function [%d:0] %s(input [%d:0] ir_word);\n    casez(ir_word)\n", ew-1, fn, w-1)
			for _, k := range dec.ops {
				op := &desc.Ops[k]
				fmt.Fprintf(&s, "        %s: %s = %d'h%X; // %s\n", op.pat.casez(), fn, ew, op.Op, op.Name)
			}
			fmt.Fprintf(&s, "        default: %s = %d'h%X;\n    endcase\nendfunction\n", fn, ew, def)
			fmt.Fprintf(&s, "\n// instruction word to microcode address\n")
			fmt.Fprintf(&s, "function [%d:0] %s_ua(input [%d:0] ir_word);\n", aw-1, fn, w-1)
			fmt.Fprintf(&s, "    %s_ua = %d'd%d * %s(ir_word);\nendfunction\n", fn, aw, elen, fn)
		}
		for _, ms := range dec.sels {
			mw := clog2(len(ms.modes) + 1)
			fmt.Fprintf(&s, "\n// addressing modes for selector %s. NONE: no rule matches\nlocalparam %s_W = %d;\nlocalparam [%d:0]", ms.name, strings.ToUpper(ms.name), mw, mw-1)
			for k, m := range append(ms.modes, "none") {
				if k > 0 {
					s.WriteString(",")
				}
				fmt.Fprintf(&s, "\n    %s = %d'd%d", mode_param(ms.name, m), mw, k)
			}
			s.WriteString(";\n")
			fmt.Fprintf(&s, "function [%d:0] %s_sel(input [%d:0] ir_word);\n    casez(ir_word)\n", mw-1, ms.name, w-1)
			for _, r := range ms.rules {
				fmt.Fprintf(&s, "        %s: %s_sel = %s;\n", r.pat.casez(), ms.name, mode_param(ms.name, ms.modes[r.mode]))
			}
			fmt.Fprintf(&s, "        default: %s_sel = %s;\n    endcase\nendfunction\n", ms.name, mode_param(ms.name, "none"))
		}
		for _, j := range desc.Cfg.Jumps {
			ms := dec.find_sel(j.Modes)
			fn := strings.ToLower(j.Name) + "_ua"
			fmt.Fprintf(&s, "\n// microcode address of the %s procedure for the selected mode\n", strings.ToLower(j.Name))
			fmt.Fprintf(&s, "function [%d:0] %s(input [%d:0] ir_word);\n    case(%s_sel(ir_word))\n", aw-1, fn, w-1, ms.name)
			for _, m := range ms.modes {
				p, f := j.Procs[m]
				if !f {
					continue
				}
				k := desc.find_proc(p)
				fmt.Fprintf(&s, "        %s: %s = %s; // %s\n", mode_param(ms.name, m), fn, desc.ua_text(desc.Chunks[k].Start, aw), p)
			}
			fmt.Fprintf(&s, "        default: %s = %s; // error entry\n    endcase\nendfunction\n", fn, desc.ua_text(def, aw))
		}
	}
	if e := desc.dump_bus_consts(&s); e != nil {
		return e
	}
	desc.dump_conds(&s, params)
	desc.dump_rep_consts(&s, params)
	s.WriteString("/* verilator lint_on CASEOVERLAP */\n")
	return os.WriteFile(fname+"_dec.vh", []byte(s.String()), 0644)
}

// rep_width is the declared width of the counter constants, or the
// smallest one that holds them
func (desc *UcDesc) rep_width() int {
	if desc.Cfg.Rep.Width > 0 {
		return desc.Cfg.Rep.Width
	}
	maxk := 1
	for _, v := range desc.Cfg.Rep.Load {
		n, e := strconv.Atoi(v)
		if e == nil && n > maxk {
			maxk = n
		}
	}
	return clog2(maxk + 1)
}

func (desc *UcDesc) jsr_depth() int {
	if desc.Cfg.JsrDepth > 0 {
		return desc.Cfg.JsrDepth
	}
	return 1
}

// if_param finds the signal that holds the condition field
func if_param(params []UcParam) (*UcParam, string) {
	for k := range params {
		p := &params[k]
		if p.Name == "IF" {
			return p, "if_sel"
		}
		if len(p.Values) == 0 && strings.HasSuffix(p.Name, "_IF") {
			return p, strings.ToLower(p.Name)
		}
	}
	return nil, ""
}

type rom_ext struct {
	Dyn       []UcDynJsr
	Packed    bool
	Fields    bool
	FieldDecl template.HTML // not escaped
	External  bool
	Cond      bool
	En, IfSig string
}

func (desc *UcDesc) rom_ext(params []UcParam) rom_ext {
	r := rom_ext{Dyn: desc.dyn_jsrs(params), En: "1", External: strings.EqualFold(desc.Cfg.Rom, "external") || desc.is_dict(), Packed: desc.pk != nil}
	if desc.has_fields() {
		r.Fields, r.FieldDecl = true, template.HTML(field_decl(params))
	}
	if len(desc.Cfg.Conds) == 0 {
		return r
	}
	if _, sig := if_param(params); sig != "" {
		r.Cond, r.En, r.IfSig = true, "cond_ok", sig
	}
	return r
}

// dump_conds makes ucode_cond, which picks the condition named by the if
// field from the ucode_conds vector. The RTL builds ucode_conds once, with
// one bit per configured condition
func (desc *UcDesc) dump_conds(s *strings.Builder, params []UcParam) {
	conds := desc.Cfg.Conds
	if len(conds) == 0 {
		return
	}
	fmt.Fprintf(s, "\n// conditions: bit positions in ucode_conds\nlocalparam UCODE_NCOND = %d", len(conds))
	for k, c := range conds {
		fmt.Fprintf(s, ",\n    COND_%s = %d", strings.ToUpper(c.Name), k)
	}
	s.WriteString(";\n")
	par, _ := if_param(params)
	if par == nil {
		return
	}
	fmt.Fprintf(s, "function ucode_cond(input [%d:0] sel, input [%d:0] conds);\n    case(sel)\n", par.Bw-1, len(conds)-1)
	for _, c := range conds {
		name := strings.ToUpper(c.Name)
		if len(par.Values) == 0 {
			if par.Name == name+"_IF" {
				fmt.Fprintf(s, "        1'b1: ucode_cond = conds[COND_%s];\n", name)
			}
			continue
		}
		for _, v := range par.Values {
			if v == name {
				fmt.Fprintf(s, "        %s_IF: ucode_cond = conds[COND_%s];\n", name, name)
			}
		}
	}
	s.WriteString("        default: ucode_cond = 1'b1;\n    endcase\nendfunction\n")
}

func remove_outputs(prefix string) {
	for _, ext := range []string{".uc", ".vh", "_param.vh", "_dec.vh", "_fields.vh", "_cfg.vh", "_dict.vh"} {
		os.Remove(prefix + ext)
	}
}

func mode_param(sel, mode string) string { return strings.ToUpper(sel + "_" + mode) }

// dump_rep_consts makes a function that converts the counter-load field
// into its constant count, so new constants need no RTL change
func (desc *UcDesc) dump_rep_consts(s *strings.Builder, params []UcParam) {
	rep := desc.Cfg.Rep
	if rep.Field == "" {
		return
	}
	field := strings.ToUpper(rep.Field)
	var par *UcParam
	for k := range params {
		if params[k].Name == field || strings.HasSuffix(params[k].Name, "_"+field) {
			par = &params[k]
		}
	}
	cw := desc.rep_width()
	fmt.Fprintf(s, "\n// width of the %s counter constants\nlocalparam %s_VAL_W = %d;\n", strings.ToLower(rep.Field), field, cw)
	if par == nil {
		return
	}
	fn := strings.ToLower(rep.Field) + "_const"
	fmt.Fprintf(s, "\n// constant counts for the %s field. Operand loads give zero\n", strings.ToLower(rep.Field))
	fmt.Fprintf(s, "function [%d:0] %s(input [%d:0] sel);\n    case(sel)\n", cw-1, fn, par.Bw-1)
	keys := make([]string, 0, len(rep.Load))
	for k := range rep.Load {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		n, e := strconv.Atoi(rep.Load[k])
		if e != nil {
			continue
		}
		name := strings.ToUpper(k + "_" + rep.Field)
		if len(par.Values) == 0 {
			if par.Name == name {
				fmt.Fprintf(s, "        1'b1: %s = %d'd%d;\n", fn, cw, n)
			}
			continue
		}
		for _, v := range par.Values {
			if v == strings.ToUpper(k) {
				fmt.Fprintf(s, "        %s: %s = %d'd%d;\n", name, fn, cw, n)
			}
		}
	}
	fmt.Fprintf(s, "        default: %s = %d'd0;\n    endcase\nendfunction\n", fn, cw)
	fn1 := strings.ToLower(rep.Field) + "_max1"
	fmt.Fprintf(s, "\n// operand1 loads of the %s field: the counter takes max(n,1)\n", strings.ToLower(rep.Field))
	fmt.Fprintf(s, "function %s(input [%d:0] sel);\n    case(sel)\n", fn1, par.Bw-1)
	for _, k := range keys {
		if !strings.EqualFold(rep.Load[k], "operand1") {
			continue
		}
		name := strings.ToUpper(k + "_" + rep.Field)
		if len(par.Values) == 0 {
			if par.Name == name {
				fmt.Fprintf(s, "        1'b1: %s = 1'b1;\n", fn1)
			}
			continue
		}
		for _, v := range par.Values {
			if v == strings.ToUpper(k) {
				fmt.Fprintf(s, "        %s: %s = 1'b1;\n", name, fn1)
			}
		}
	}
	fmt.Fprintf(s, "        default: %s = 1'b0;\n    endcase\nendfunction\n", fn1)
}
