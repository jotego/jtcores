/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-11-2026 */

package ucode

// Static path checker used by the opt-in extensions: per-mode and
// per-condition cycle counts, rep loops, bus-lane occupancy and strict mode.
// It follows every path from each op (for each mode) and each procedure,
// through jsr calls, dynamic jumps, conditional jumps and rep loops, one
// microcode step per cycle.

import (
	"fmt"
	"sort"
	"strconv"
	"strings"
)

type UcBusCfg struct {
	Start   []string             `yaml:"start"`   // tokens that start a bus transaction
	Read    []string             `yaml:"read"`    // start tokens whose transaction captures data
	Use     []string             `yaml:"use"`     // tokens that consume the captured data
	Length  int                  `yaml:"length"`  // steps per transaction
	Capture int                  `yaml:"capture"` // offset of the step that captures data
	Align   int                  `yaml:"align"`   // starts fall on multiples of this (default cycle_factor)
	Kinds   map[string]UcBusKind `yaml:"kinds"`   // start token -> its own length and capture
	Steps   map[string]int       `yaml:"steps"`   // named steps (strobes, WAIT sample) exported to the RTL
}

type UcBusKind struct {
	Length  int            `yaml:"length"`
	Capture int            `yaml:"capture"`
	Steps   map[string]int `yaml:"steps"`
}

type UcRepCfg struct {
	Begin string            `yaml:"begin"` // token on the first step of the repeated block
	End   string            `yaml:"end"`   // token on its last step
	Field string            `yaml:"field"` // microcode field that loads the counter
	Load  map[string]string `yaml:"load"`  // field value -> constant count, operand or operand1
	Zero  string            `yaml:"zero"`  // condition that is true when the count is zero
	Width int               `yaml:"width"` // width of the counter constants (<FIELD>_VAL_W)
}

// A condition gates the jsr on the same line: <name>_if, <proc>_jsr
type UcCond struct {
	Name string `yaml:"name"`
	Alt  string `yaml:"alt"`  // path label when the condition is true
	Else string `yaml:"else"` // path label when it is false (default: none)
}

// cycle declaration: an integer, or a map of modes or path labels
type cyc_decl struct {
	all   int
	keyed map[string]*cyc_decl
}

type check_root struct {
	id, mode string
	ua       int
	decl     *cyc_decl
	iter     int // expected steps per iteration
	proc     bool
	steps    bool // the declaration is in steps, not cycles
	entry    bool // an op, a procedure that no jsr calls, or one marked entry: true
}

type check_row struct {
	id, mode, label    string
	exp, act           int
	exp_iter, act_iter int
	ok                 bool
}

type checker struct {
	desc   *UcDesc
	code   []string
	k      int
	tok    map[string]int // upper-case token -> role flags
	kinds  map[string]UcBusKind
	conds  map[string]*UcCond
	labels map[string]bool
	called map[string]bool // procedures reached by jsr or dynamic jumps
	rows   []check_row
	errs   []string
	warns  []string
	paths  []check_path
}

type check_path struct {
	id  string
	res path_result
}

const (
	max_path_steps = 1 << 16
	max_forks      = 256
)

// token roles
const (
	role_end = 1 << iota
	role_start
	role_read
	role_use
	role_begin
	role_repend
	role_load
)

func (desc *UcDesc) uses_ext() bool {
	cfg := &desc.Cfg
	if cfg.Strict || len(cfg.Modes) > 0 || len(cfg.Jumps) > 0 || cfg.Bus.Length > 0 || cfg.Rep.End != "" ||
		len(cfg.Conds) > 0 || cfg.JsrDepth != 0 || cfg.Rom != "" || cfg.Layout != "" || cfg.RomAw != 0 || desc.has_fields() {
		return true
	}
	for _, op := range desc.Ops {
		if op.Match != "" || (op.decl != nil && op.decl.keyed != nil) || op.Iter != 0 || op.Steps != 0 {
			return true
		}
	}
	for _, ch := range desc.Chunks {
		if (ch.decl != nil && ch.decl.keyed != nil) || ch.Iter != 0 || ch.Steps != 0 {
			return true
		}
	}
	return false
}

func (desc *UcDesc) parse_cycles() error {
	for k := range desc.Ops {
		op := &desc.Ops[k]
		d, e := parse_cycle_value(op.CyclesRaw, 0)
		if e != nil {
			return fmt.Errorf("OP %s: %w", op.Name, e)
		}
		op.decl = d
		if d != nil && d.keyed == nil {
			op.Cycles = d.all
		}
	}
	for k := range desc.Chunks {
		ch := &desc.Chunks[k]
		d, e := parse_cycle_value(ch.CyclesRaw, 0)
		if e != nil {
			return fmt.Errorf("procedure %s: %w", ch.Name, e)
		}
		ch.decl = d
		if d != nil && d.keyed == nil {
			ch.Cycles = d.all
		}
	}
	return nil
}

func parse_cycle_value(raw any, depth int) (*cyc_decl, error) {
	switch v := raw.(type) {
	case nil:
		if depth > 0 {
			return nil, fmt.Errorf("empty cycle value")
		}
		return nil, nil
	case int:
		return &cyc_decl{all: v}, nil
	case map[any]any:
		if depth > 1 {
			return nil, fmt.Errorf("cycles nest at most two levels: mode, then path label")
		}
		d := &cyc_decl{keyed: make(map[string]*cyc_decl)}
		for key, val := range v {
			sub, e := parse_cycle_value(val, depth+1)
			if e != nil {
				return nil, e
			}
			d.keyed[strings.ToLower(fmt.Sprint(key))] = sub
		}
		return d, nil
	}
	return nil, fmt.Errorf("cycles must be an integer, or a map of modes or path labels")
}

func (desc *UcDesc) merge_ext_cfg(inc *UcDesc) {
	cfg, src := &desc.Cfg, &inc.Cfg
	if !cfg.Strict {
		cfg.Strict = src.Strict
	}
	if cfg.End == nil {
		cfg.End = src.End
	}
	if cfg.Decode.Func == "" {
		cfg.Decode.Func = src.Decode.Func
	}
	if cfg.Decode.Ir == "" {
		cfg.Decode.Ir = src.Decode.Ir
	}
	if cfg.Decode.Default == "" {
		cfg.Decode.Default = src.Decode.Default
	}
	if !cfg.Decode.Exclusive {
		cfg.Decode.Exclusive = src.Decode.Exclusive
	}
	if cfg.Modes == nil {
		cfg.Modes = src.Modes
	}
	if cfg.Jumps == nil {
		cfg.Jumps = src.Jumps
	}
	if cfg.Bus.Length == 0 {
		cfg.Bus = src.Bus
	}
	if cfg.Rep.End == "" {
		cfg.Rep = src.Rep
	}
	if cfg.Conds == nil {
		cfg.Conds = src.Conds
	}
	if cfg.JsrDepth == 0 {
		cfg.JsrDepth = src.JsrDepth
	}
	if cfg.Rom == "" {
		cfg.Rom = src.Rom
	}
	if cfg.Fields == nil {
		cfg.Fields = src.Fields
	}
	if cfg.Flags == nil {
		cfg.Flags = src.Flags
	}
	if cfg.Layout == "" {
		cfg.Layout = src.Layout
	}
	if cfg.RomAw == 0 {
		cfg.RomAw = src.RomAw
	}
}

func (desc *UcDesc) run_checks(code []string) (*checker, error) {
	chk := &checker{desc: desc, code: code, k: max(desc.Cfg.CycleK, 1)}
	e := chk.validate_cfg()
	if e != nil {
		return nil, e
	}
	if e = chk.make_tokens(); e != nil {
		return nil, e
	}
	if e = chk.check_fields(); e != nil {
		return nil, e
	}
	chk.find_called()
	chk.warn_unused()
	roots, e := chk.make_roots()
	if e != nil {
		return nil, e
	}
	if !desc.Cfg.Strict && !desc.Cfg.IgnoreCycles {
		if e = chk.pad(roots); e != nil {
			return nil, e
		}
	}
	for k := range roots {
		chk.check_root(&roots[k])
	}
	chk.check_modes()
	chk.check_boundaries()
	sort.Strings(chk.errs)
	sort.Strings(chk.warns)
	return chk, nil
}

func (chk *checker) validate_cfg() error {
	desc := chk.desc
	cfg := &desc.Cfg
	if cfg.Strict && cfg.IgnoreCycles {
		return fmt.Errorf("strict and ignore_cycles cannot be used together")
	}
	if e := desc.check_layout(); e != nil {
		return e
	}
	if cfg.Strict && !desc.has_fields() {
		return fmt.Errorf("strict mode needs declared fields or flags (config.fields, config.flags)")
	}
	if cfg.Rom != "" && !strings.EqualFold(cfg.Rom, "external") && !strings.EqualFold(cfg.Rom, "dict") {
		return fmt.Errorf("config.rom can only be \"external\" or \"dict\"")
	}
	for _, op := range desc.Ops {
		if op.Steps != 0 {
			return fmt.Errorf("OP %s: steps is only for procedures. Declare cycles", op.Name)
		}
	}
	for _, ch := range desc.Chunks {
		if ch.Steps != 0 && ch.decl != nil {
			return fmt.Errorf("procedure %s sets both cycles and steps", ch.Name)
		}
	}
	chk.conds = make(map[string]*UcCond)
	chk.labels = map[string]bool{"": true}
	for k := range cfg.Conds {
		c := &cfg.Conds[k]
		name := strings.ToUpper(c.Name)
		if name == "" || strings.Contains(name, "_") || chk.conds[name] != nil {
			return fmt.Errorf("Invalid or repeated condition name %q", c.Name)
		}
		c.Alt, c.Else = strings.ToLower(c.Alt), strings.ToLower(c.Else)
		if c.Alt == "" {
			return fmt.Errorf("Condition %s needs an alt label", c.Name)
		}
		chk.conds[name] = c
		chk.labels[c.Alt], chk.labels[c.Else] = true, true
	}
	if cfg.Rep.Zero != "" && chk.conds[strings.ToUpper(cfg.Rep.Zero)] == nil {
		return fmt.Errorf("rep.zero names an unknown condition %s", cfg.Rep.Zero)
	}
	dec := desc.dec
	if dec == nil {
		return nil
	}
	for l := range chk.labels {
		if dec.mode_of[l] != nil {
			return fmt.Errorf("Path label %s is also a mode name", l)
		}
	}
	for _, j := range cfg.Jumps {
		if desc.find_proc(j.Name) >= 0 {
			return fmt.Errorf("Dynamic jump %s has the same name as a procedure", j.Name)
		}
		for _, m := range sorted_keys(j.Procs) {
			k := desc.find_proc(j.Procs[m])
			if k < 0 || desc.Chunks[k].Start < 0 {
				return fmt.Errorf("Dynamic jump %s: procedure %s does not exist or has no fixed entry", j.Name, j.Procs[m])
			}
		}
	}
	name := cfg.Decode.Default
	if name == "" {
		name = cfg.BusError
	}
	if name == "" {
		return fmt.Errorf("The decoder needs an error entry: set bus_error or decode.default")
	}
	if desc.find_proc(name) < 0 {
		return fmt.Errorf("The decoder default procedure %s does not exist", name)
	}
	if desc.default_entry() < 0 {
		return fmt.Errorf("The decoder default procedure %s has no entry (no free entry for the bus_error copy?)", name)
	}
	return nil
}

func (chk *checker) make_tokens() error {
	cfg := &chk.desc.Cfg
	chk.tok = make(map[string]int)
	add := func(tk string, role int) {
		if tk = strings.ToUpper(tk); tk != "" {
			chk.tok[tk] |= role
		}
	}
	end := cfg.End
	if end == nil {
		end = []string{"ni", "halt"}
	}
	for _, each := range end {
		add(each, role_end)
	}
	bus := &cfg.Bus
	if bus.Length > 0 {
		if len(bus.Start) == 0 {
			return fmt.Errorf("bus: set the start tokens")
		}
		if bus.Capture < 0 || bus.Capture >= bus.Length {
			return fmt.Errorf("bus: capture must be between 0 and length-1")
		}
		if bus.Align < 0 {
			return fmt.Errorf("bus: align cannot be negative")
		}
		for _, each := range bus.Start {
			add(each, role_start)
		}
		chk.kinds = make(map[string]UcBusKind)
		for _, tk := range sorted_keys(bus.Kinds) {
			kind := bus.Kinds[tk]
			if chk.tok[strings.ToUpper(tk)]&role_start == 0 {
				return fmt.Errorf("bus: kind %s is not a start token", tk)
			}
			if kind.Length <= 0 || kind.Capture < 0 || kind.Capture >= kind.Length {
				return fmt.Errorf("bus: kind %s needs a length and a capture step below it", tk)
			}
			chk.kinds[strings.ToUpper(tk)] = kind
		}
		for _, each := range bus.Read {
			if chk.tok[strings.ToUpper(each)]&role_start == 0 {
				return fmt.Errorf("bus: read token %s is not a start token", each)
			}
			add(each, role_read)
		}
		for _, each := range bus.Use {
			add(each, role_use)
		}
	}
	rep := &cfg.Rep
	if rep.End != "" || rep.Begin != "" {
		if rep.End == "" || rep.Begin == "" || rep.Field == "" {
			return fmt.Errorf("rep: set begin, end and field")
		}
		if strings.EqualFold(rep.Begin, rep.End) {
			return fmt.Errorf("rep: begin and end must be different tokens")
		}
		if cfg.Strict && rep.Width <= 0 {
			return fmt.Errorf("rep: declare width in strict mode")
		}
		add(rep.Begin, role_begin)
		add(rep.End, role_repend)
		for _, k := range sorted_keys(rep.Load) {
			n, err := strconv.Atoi(rep.Load[k])
			if err == nil && n < 1 {
				return fmt.Errorf("rep: constant count for %s must be at least 1", k)
			}
			if err == nil && rep.Width > 0 && n >= 1<<rep.Width {
				return fmt.Errorf("rep: constant %d for %s does not fit in rep.width (%d bits)", n, k, rep.Width)
			}
			if v := strings.ToLower(rep.Load[k]); err != nil && v != "operand" && v != "operand1" {
				return fmt.Errorf("rep: load %s must be a count, operand or operand1", k)
			}
			if strings.EqualFold(rep.Load[k], "operand") && rep.Zero == "" && cfg.Strict {
				return fmt.Errorf("rep: operand load %s needs rep.zero, or use operand1 (strict mode)", k)
			}
			add(k+"_"+rep.Field, role_load)
		}
	}
	return nil
}

// check_fields rejects two values of the same field on one line, which the
// encoder would OR into a third value
func (chk *checker) check_fields() error {
	for ua, line := range chk.code {
		seen := make(map[string]string)
		for tk := range strings.FieldsSeq(line) {
			parts := strings.Split(tk, "_")
			if len(parts) != 2 {
				continue
			}
			if old, f := seen[parts[1]]; f && old != parts[0] {
				return fmt.Errorf("%s: two values of field %s on one line: %s_%s and %s",
					chk.where(ua), parts[1], old, parts[1], tk)
			}
			seen[parts[1]] = parts[0]
		}
	}
	return nil
}

func (chk *checker) where(ua int) string {
	elen := chk.desc.Cfg.EntryLen
	return fmt.Sprintf("microcode %X:%X (%s)", ua/elen, ua%elen, chk.code[ua])
}

func (chk *checker) find_called() {
	desc := chk.desc
	chk.called = make(map[string]bool)
	for _, line := range chk.code {
		for tk := range strings.FieldsSeq(line) {
			if before, ok := strings.CutSuffix(tk, "_JSR"); ok {
				chk.called[before] = true
			}
		}
	}
	for _, j := range desc.Cfg.Jumps {
		if !chk.called[strings.ToUpper(j.Name)] {
			continue
		}
		for _, p := range j.Procs {
			chk.called[strings.ToUpper(p)] = true
		}
	}
}

// warn_unused reports configured tokens that the microcode never uses, and
// rep blocks without an end in the same entry
func (chk *checker) warn_unused() {
	desc := chk.desc
	cfg := &desc.Cfg
	used := make(map[string]bool)
	for _, line := range chk.code {
		for tk := range strings.FieldsSeq(line) {
			used[tk] = true
		}
	}
	check := func(what string, list []string) {
		for _, tk := range list {
			if !used[strings.ToUpper(tk)] {
				chk.warns = append(chk.warns, fmt.Sprintf("%s token %s never appears", what, tk))
			}
		}
	}
	check("end", cfg.End)
	check("bus start", cfg.Bus.Start)
	check("bus use", cfg.Bus.Use)
	if cfg.Rep.Begin != "" {
		check("rep", []string{cfg.Rep.Begin, cfg.Rep.End})
		for _, k := range sorted_keys(cfg.Rep.Load) {
			check("rep load", []string{k + "_" + cfg.Rep.Field})
		}
	}
	for _, c := range cfg.Conds {
		check("condition", []string{c.Name + "_if"})
	}
	if cfg.Rep.Begin == "" {
		return
	}
	elen := cfg.EntryLen
	begin, end := strings.ToUpper(cfg.Rep.Begin), strings.ToUpper(cfg.Rep.End)
	for base := 0; base < len(chk.code); base += elen {
		has_b, has_e := false, false
		for ua := base; ua < base+elen && ua < len(chk.code); ua++ {
			for tk := range strings.FieldsSeq(chk.code[ua]) {
				has_b = has_b || tk == begin
				has_e = has_e || tk == end
			}
		}
		if has_b && !has_e {
			chk.warns = append(chk.warns, fmt.Sprintf("entry %X has %s without %s", base/elen, cfg.Rep.Begin, cfg.Rep.End))
		}
	}
}

func (chk *checker) make_roots() ([]check_root, error) {
	desc := chk.desc
	elen := desc.Cfg.EntryLen
	roots := make([]check_root, 0, len(desc.Ops)+len(desc.Chunks))
	add := func(r check_root) error {
		modes, e := chk.norm_decl(r.id, r.decl)
		if e != nil {
			return e
		}
		if len(modes) == 0 {
			modes = []string{""}
		}
		for _, m := range modes {
			r.mode = m
			roots = append(roots, r)
		}
		return nil
	}
	for _, op := range desc.Ops {
		if k, _ := find_chunk(op.Name, desc); k < 0 {
			continue
		}
		e := add(check_root{id: op.Id(), ua: op.Op * elen, iter: op.Iter * chk.k, decl: op.decl, entry: true})
		if e != nil {
			return nil, e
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
		if start < 0 {
			continue
		}
		decl := ch.decl
		if ch.Steps != 0 {
			decl = &cyc_decl{all: ch.Steps}
		}
		r := check_root{id: ch.Name, ua: start * elen, iter: ch.Iter * chk.k, decl: decl, proc: true, steps: ch.Steps != 0}
		r.entry = ch.Entry || !chk.called[strings.ToUpper(ch.Name)]
		if e := add(r); e != nil {
			return nil, e
		}
	}
	return roots, nil
}

// norm_decl converts a declaration to steps, normalizes its labels and
// returns its modes. Plain integers are in cycles, except procedure steps
func (chk *checker) norm_decl(id string, d *cyc_decl) ([]string, error) {
	if d == nil {
		return nil, nil
	}
	if d.keyed == nil {
		return nil, nil
	}
	var modes []string
	nlabels := 0
	norm := make(map[string]*cyc_decl)
	for _, key := range sorted_keys(d.keyed) {
		sub := d.keyed[key]
		if chk.desc.dec != nil && chk.desc.dec.mode_of[key] != nil {
			modes = append(modes, key)
			if sub.keyed != nil {
				labels := make(map[string]*cyc_decl)
				for _, l := range sorted_keys(sub.keyed) {
					nl, e := chk.norm_label(id, l)
					if e != nil {
						return nil, e
					}
					if sub.keyed[l].keyed != nil {
						return nil, fmt.Errorf("%s: label %s needs an integer", id, l)
					}
					labels[nl] = sub.keyed[l]
				}
				sub.keyed = labels
			}
			norm[key] = sub
			continue
		}
		nl, e := chk.norm_label(id, key)
		if e != nil {
			return nil, e
		}
		if sub.keyed != nil {
			return nil, fmt.Errorf("%s: label %s needs an integer", id, key)
		}
		norm[nl] = sub
		nlabels++
	}
	if len(modes) > 0 && nlabels > 0 {
		return nil, fmt.Errorf("%s: cycles mix modes and path labels at one level", id)
	}
	d.keyed = norm
	return modes, nil
}

func (chk *checker) norm_label(id, l string) (string, error) {
	for part := range strings.SplitSeq(l, "+") {
		if !chk.labels[part] {
			return "", fmt.Errorf("%s: %q is neither a mode nor a path label", id, l)
		}
	}
	return make_label(strings.Split(l, "+")), nil
}

func make_label(parts []string) string {
	set := make(map[string]bool)
	for _, p := range parts {
		if p != "" {
			set[p] = true
		}
	}
	return strings.Join(sorted_keys(set), "+")
}

// expected gives the declared steps for a mode and label
func (chk *checker) expected(d *cyc_decl, mode, label string, in_steps bool) (int, bool) {
	k := chk.k
	if in_steps {
		k = 1
	}
	if d == nil {
		return 0, false
	}
	if mode != "" && d.keyed != nil {
		d = d.keyed[mode]
		if d == nil {
			return 0, false
		}
	}
	if d.keyed == nil {
		return d.all * k, d.all != 0
	}
	sub := d.keyed[label]
	if sub == nil {
		return 0, false
	}
	return sub.all * k, true
}

func sorted_keys[V any](m map[string]V) []string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	return keys
}

// pad applies the legacy leading-idle padding to the paths that the legacy
// counter understands. Paths with dynamic or conditional jumps, rep loops or
// per-mode cycles are only checked
func (chk *checker) pad(roots []check_root) error {
	desc := chk.desc
	desc.nopad = make(map[int]bool)
	for k := range roots {
		r := &roots[k]
		keyed := r.decl != nil && r.decl.keyed != nil
		for _, res := range chk.walk(r, 1) {
			if r.mode != "" || keyed || r.iter != 0 || res.used_ext || len(res.errs) > 0 {
				desc.nopad[r.ua] = true
			}
		}
	}
	for _, ch := range desc.Chunks {
		if ch.Start < 0 {
			desc.nopad[ch.Start*desc.Cfg.EntryLen] = true
		} // copied procedures
		if ch.Steps != 0 && ch.Start >= 0 {
			desc.nopad[ch.Start*desc.Cfg.EntryLen] = true
		}
	}
	return fix_cycles(chk.code, desc, desc.opts.Verbose)
}

func (chk *checker) check_root(r *check_root) {
	desc := chk.desc
	id := r.id
	if r.mode != "" {
		id += " mode " + r.mode
	}
	first := chk.walk(r, 1)
	var_rep, zero_rep := false, false
	bad := false
	for _, res := range first {
		var_rep = var_rep || res.var_rep
		zero_rep = zero_rep || res.zero_rep
		chk.add_errs(id, res)
		bad = bad || len(res.errs) > 0
	}
	trials := []int{1}
	if var_rep {
		trials = []int{1, 2, 3}
		if zero_rep {
			trials = []int{0, 1, 2, 3}
		}
	}
	costs := make(map[int]map[string]int) // trial -> label -> steps
	for _, n := range trials {
		results := first
		if n != 1 {
			results = chk.walk(r, n)
			for _, res := range results {
				chk.add_errs(id, res)
				bad = bad || len(res.errs) > 0
			}
		}
		costs[n] = make(map[string]int)
		for _, res := range results {
			if len(res.errs) > 0 {
				continue
			}
			if old, f := costs[n][res.label]; f && old != res.steps {
				chk.errs = append(chk.errs, fmt.Sprintf("%s: two paths labelled %q cost %d and %d steps", id, res.label, old, res.steps))
				bad = true
			}
			costs[n][res.label] = res.steps
			if res.terminal && r.entry {
				chk.paths = append(chk.paths, check_path{id: path_id(id, res.label), res: res})
			}
		}
	}
	if bad || desc.Cfg.IgnoreCycles {
		return
	}
	reached := make(map[string]bool)
	for _, label := range sorted_keys(costs[1]) {
		reached[label] = true
		act, act_iter := costs[1][label], 0
		if var_rep {
			for _, n := range trials {
				if _, f := costs[n][label]; !f {
					chk.errs = append(chk.errs, fmt.Sprintf("%s: path %q is only reached for some loop counts", id, label))
					return
				}
			}
			act_iter = costs[2][label] - costs[1][label]
			act = costs[1][label] - act_iter
			for _, n := range trials {
				if costs[n][label] != act+n*act_iter {
					chk.errs = append(chk.errs, fmt.Sprintf("%s: the loop cost is not linear in the count (n=%d)", path_id(id, label), n))
					return
				}
			}
		}
		exp, declared := chk.expected(r.decl, r.mode, label, r.steps)
		if !declared && r.iter == 0 {
			if desc.Cfg.Strict {
				chk.errs = append(chk.errs, fmt.Sprintf("%s: missing cycle declaration", path_id(id, label)))
			}
			continue
		}
		row := check_row{id: r.id, mode: r.mode, label: label, exp: exp, act: act, exp_iter: r.iter, act_iter: act_iter}
		row.ok = row.exp == row.act && row.exp_iter == row.act_iter
		chk.rows = append(chk.rows, row)
	}
	// declared labels that no path reaches
	d := r.decl
	if d != nil && r.mode != "" && d.keyed != nil {
		d = d.keyed[r.mode]
	}
	if d == nil || d.keyed == nil {
		return
	}
	for _, l := range sorted_keys(d.keyed) {
		if !reached[l] {
			chk.errs = append(chk.errs, fmt.Sprintf("%s: declares path %q, which no path reaches", id, l))
		}
	}
}

func path_id(id, label string) string {
	if label == "" {
		return id
	}
	return id + " path " + label
}

func (chk *checker) add_errs(id string, res path_result) {
	for _, e := range res.errs {
		chk.errs = append(chk.errs, path_id(id, res.label)+": "+e)
	}
}

// check_modes verifies that the modes an op declares are exactly those its
// decode pattern can select
func (chk *checker) check_modes() {
	desc := chk.desc
	for opk, op := range desc.Ops {
		if op.decl == nil || op.decl.keyed == nil || desc.dec == nil {
			continue
		}
		var ms *mode_sel
		modes := make(map[string]bool)
		mixed := false
		for _, m := range sorted_keys(op.decl.keyed) {
			cur := desc.dec.mode_of[m]
			if cur == nil {
				continue
			}
			modes[m] = true
			if ms != nil && cur != ms {
				mixed = true
			}
			ms = cur
		}
		if mixed {
			chk.errs = append(chk.errs, fmt.Sprintf("%s: modes from different selectors", op.Id()))
			continue
		}
		if ms == nil {
			continue
		}
		found, ok := desc.reachable_modes(opk, ms)
		if !ok {
			if desc.Cfg.Strict {
				chk.errs = append(chk.errs, fmt.Sprintf("%s: mode coverage cannot be checked (needs a match pattern of at most %d bits)",
					op.Id(), max_table_width))
			}
			continue
		}
		for _, m := range sorted_keys(found) {
			if m == "" {
				chk.errs = append(chk.errs, fmt.Sprintf("%s: some words select no %s mode", op.Id(), ms.name))
				continue
			}
			if !modes[m] {
				chk.errs = append(chk.errs, fmt.Sprintf("%s: decodes mode %s but declares no cycles for it", op.Id(), m))
			}
		}
		for _, m := range sorted_keys(modes) {
			if !found[m] {
				chk.errs = append(chk.errs, fmt.Sprintf("%s: declares mode %s, which its pattern never selects", op.Id(), m))
			}
		}
	}
}

// check_boundaries: a path that ends with an end token can be followed by
// any entry path. The transaction still in flight at its end, and data it
// has not captured yet, constrain the start of every entry path
func (chk *checker) check_boundaries() {
	if chk.desc.Cfg.Bus.Length == 0 {
		return
	}
	busy, capt := 0, 0
	var busy_id, capt_id string
	for _, p := range chk.paths {
		if p.res.busy_tail > busy {
			busy, busy_id = p.res.busy_tail, p.id
		}
		if p.res.cap_tail > capt {
			capt, capt_id = p.res.cap_tail, p.id
		}
	}
	seen := make(map[string]bool)
	for _, p := range chk.paths {
		var msg string
		if p.res.first_start >= 0 && p.res.first_start < busy {
			msg = fmt.Sprintf("%s: starts a bus transaction at step %d, but %s leaves one in flight for %d steps",
				p.id, p.res.first_start, busy_id, busy)
		}
		if p.res.first_use >= 0 && p.res.first_use < capt {
			msg = fmt.Sprintf("%s: uses captured data at step %d, but %s captures it at step %d",
				p.id, p.res.first_use, capt_id, capt-1)
		}
		if msg != "" && !seen[msg] {
			seen[msg] = true
			chk.errs = append(chk.errs, msg)
		}
	}
}

func (chk *checker) bad_rows() int {
	bad := 0
	for _, r := range chk.rows {
		if !r.ok {
			bad++
		}
	}
	return bad
}

func fmt_cost(fixed, iter int) string {
	if iter == 0 {
		return strconv.Itoa(fixed)
	}
	return fmt.Sprintf("%d+%dn", fixed, iter)
}

func (chk *checker) report(all bool) {
	header := false
	for _, r := range chk.rows {
		if r.ok && !all {
			continue
		}
		if !header {
			fmt.Printf("ucode cycle check (steps, cycle_factor %d)\n", chk.desc.Cfg.CycleK)
			fmt.Printf("%-32s | %-6s | %-12s | %-10s | %-10s |\n", "op/procedure", "mode", "path", "expected", "actual")
			header = true
		}
		mark := ""
		if !r.ok {
			mark = "<>"
		}
		fmt.Printf("%-32s | %-6s | %-12s | %-10s | %-10s | %s\n", r.id, r.mode, r.label,
			fmt_cost(r.exp, r.exp_iter), fmt_cost(r.act, r.act_iter), mark)
	}
	for _, e := range chk.errs {
		fmt.Println("ucode check:", e)
	}
}

func (chk *checker) verdict(modname, fname string) error {
	desc := chk.desc
	for _, w := range chk.warns {
		fmt.Println("ucode warning:", w)
	}
	bad := chk.bad_rows()
	fname = strings.TrimSuffix(fname, ".yaml")
	if desc.Cfg.Strict {
		if bad == 0 && len(chk.errs) == 0 && desc.missing == 0 {
			if desc.opts.Report {
				chk.report(true)
			}
			return nil
		}
		chk.report(desc.opts.Report)
		return fmt.Errorf("%s/%s (strict): %d cycle mismatches, %d check errors, %d ops without ucode. No files written",
			modname, fname, bad, len(chk.errs), desc.missing)
	}
	if desc.opts.Report || len(chk.errs) > 0 {
		chk.report(desc.opts.Report)
	}
	warn_inaccurate(bad, "paths", modname, fname, desc.opts.Report)
	return nil
}
