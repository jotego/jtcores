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

type path_result struct {
	label       string
	steps       int
	terminal    bool // ended by an end token, not by ret
	used_ext    bool // went through a dynamic or conditional jump, or a rep loop
	var_rep     bool // a loop count came from an operand
	zero_rep    bool // that operand can be zero (rep.zero is set and the load is not operand1)
	first_start int
	first_use   int // first use of captured data before any read in the path
	busy_tail   int // steps the next path must wait before starting a transaction
	cap_tail    int // steps before the next path may use data captured here
	errs        []string
}

type walker struct {
	chk        *checker
	root       *check_root
	trial      int
	out        *[]path_result
	forks      *fork_count
	ua, base   int
	t          int
	stack      []int // logical return addresses
	bases      []int
	phys       []int // what the JSR_DEPTH-entry return storage holds
	cnt        int
	loaded     bool
	rep_begin  int
	last_start int
	last_end   int // first step after the transaction in flight
	last_read  int
	last_cap   int // capture step of the latest read
	labels     []string
	misaligned []int
	res        path_result
}

type step_info struct {
	jsr, cond                                 string
	start, read, use, end, rbegin, rend, load bool
	length, capture                           int // of the transaction this line starts
}

type fork_count struct {
	n      int
	capped bool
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
		chk.pad(roots)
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
		if find_chunk(op.Name, desc) < 0 {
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
func (chk *checker) pad(roots []check_root) {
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
	fix_cycles(chk.code, desc, Args.Verbose)
}

func (chk *checker) walk(r *check_root, trial int) []path_result {
	out := []path_result{}
	w := &walker{chk: chk, root: r, trial: trial, out: &out, forks: &fork_count{n: 1}}
	if r.proc && !r.entry {
		// a called procedure: its caller's return address is in the return storage
		w.stack, w.bases, w.phys = []int{-1}, []int{-1}, []int{-1}
	}
	w.ua = r.ua
	w.base = r.ua - r.ua%chk.desc.Cfg.EntryLen
	w.res.first_start, w.res.first_use = -1, -1
	w.last_start, w.last_read, w.rep_begin = -1, -1, -1
	w.run()
	return out
}

func (w *walker) clone() *walker {
	c := *w
	c.stack = append([]int{}, w.stack...)
	c.bases = append([]int{}, w.bases...)
	c.phys = append([]int{}, w.phys...)
	c.labels = append([]string{}, w.labels...)
	c.misaligned = append([]int{}, w.misaligned...)
	c.res.errs = append([]string{}, w.res.errs...)
	return &c
}

func (w *walker) fail(f string, args ...any) {
	w.res.errs = append(w.res.errs, fmt.Sprintf("step %d: ", w.t)+fmt.Sprintf(f, args...))
}

// abort ends the path with an error
func (w *walker) abort(f string, args ...any) bool {
	w.fail(f, args...)
	w.res.label = make_label(w.labels)
	*w.out = append(*w.out, w.res)
	return true
}

func (w *walker) run() {
	for !w.step() {
	}
}

// step runs one microcode line and returns true when the path is over
func (w *walker) step() bool {
	if w.t >= max_path_steps {
		return w.abort("the path does not end")
	}
	if w.ua < 0 || w.ua >= len(w.chk.code) {
		return w.abort("microcode address %X out of range", w.ua)
	}
	info, e := w.parse_line()
	if e != "" {
		return w.abort("%s", e)
	}
	w.bus(info)
	if info.rbegin {
		if w.rep_begin >= 0 && w.rep_begin != w.ua {
			return w.abort("nested rep blocks are not supported")
		}
		w.rep_begin = w.ua
		w.res.used_ext = true
	}
	if info.cond == "" {
		return w.control(info, true)
	}
	w.res.used_ext = true
	cond := w.chk.conds[info.cond]
	if strings.EqualFold(info.cond, w.chk.desc.Cfg.Rep.Zero) {
		if !w.loaded {
			return w.abort("rep.zero condition %s before a counter load", cond.Name)
		}
		return w.control(info, w.cnt == 0)
	}
	w.forks.n++
	if w.forks.n > max_forks {
		if w.forks.capped {
			return true
		} // reported once
		w.forks.capped = true
		return w.abort("more than %d conditional paths", max_forks)
	}
	c := w.clone()
	c.labels = append(c.labels, cond.Alt)
	if !c.control(info, true) {
		c.run()
	}
	w.labels = append(w.labels, cond.Else)
	return w.control(info, false)
}

func (w *walker) parse_line() (step_info, string) {
	var info step_info
	tok := w.chk.tok
	for tk := range strings.FieldsSeq(w.chk.code[w.ua]) {
		role := tok[tk]
		info.end = info.end || role&role_end != 0
		info.start = info.start || role&role_start != 0
		info.read = info.read || role&role_read != 0
		info.use = info.use || role&role_use != 0
		info.rbegin = info.rbegin || role&role_begin != 0
		info.rend = info.rend || role&role_repend != 0
		if role&role_load != 0 {
			w.load(tk)
			info.load = true
		}
		if role&role_start != 0 {
			length, capture := bus_kind(w.chk, tk)
			info.length, info.capture = max(info.length, length), capture
		}
		if strings.HasSuffix(tk, "_JSR") {
			if info.jsr != "" {
				return info, "more than one jsr in " + w.chk.code[w.ua]
			}
			info.jsr = strings.TrimSuffix(tk, "_JSR")
		}
		if before, ok := strings.CutSuffix(tk, "_IF"); ok {
			info.cond = before
			if w.chk.conds[info.cond] == nil {
				return info, "unknown condition " + tk
			}
		}
	}
	if info.cond != "" && info.jsr == "" {
		return info, "a condition needs a jsr on the same line"
	}
	if info.end && (info.jsr != "" || info.cond != "") {
		return info, "an end token cannot share its line with a jsr or a condition"
	}
	if info.load && info.cond != "" && strings.EqualFold(info.cond, w.chk.desc.Cfg.Rep.Zero) {
		return info, "the rep.zero test cannot share its line with the counter load"
	}
	if info.rend && info.jsr != "" {
		return info, "a rep end step cannot also jsr"
	}
	return info, ""
}

func (chk *checker) align() int {
	if a := chk.desc.Cfg.Bus.Align; a > 0 {
		return a
	}
	return chk.k
}

func bus_kind(chk *checker, tk string) (int, int) {
	if kind, f := chk.kinds[tk]; f {
		return kind.Length, kind.Capture
	}
	return chk.desc.Cfg.Bus.Length, chk.desc.Cfg.Bus.Capture
}

func (w *walker) bus(info step_info) {
	if info.use {
		if w.last_read < 0 {
			if w.res.first_use < 0 {
				w.res.first_use = w.t
			}
		} else if w.t <= w.last_read+w.last_cap {
			w.fail("captured data used %d steps after the latest read (step %d), before the capture step (%d)",
				w.t-w.last_read, w.last_read, w.last_cap)
		}
	}
	if !info.start {
		return
	}
	if w.last_start >= 0 && w.t < w.last_end {
		w.fail("bus transaction starts while the one from step %d is in flight (length %d)", w.last_start, w.last_end-w.last_start)
	}
	if w.t%w.chk.align() != 0 {
		w.misaligned = append(w.misaligned, w.t)
	}
	w.last_start, w.last_end = w.t, w.t+info.length
	if w.res.first_start < 0 {
		w.res.first_start = w.t
	}
	if info.read {
		w.last_read, w.last_cap = w.t, info.capture
	}
}

// control moves to the next line. jump is false when a condition blocks the jsr
func (w *walker) control(info step_info, jump bool) bool {
	elen := w.chk.desc.Cfg.EntryLen
	next := w.ua + 1
	if info.rend {
		if w.rep_begin < 0 {
			return w.abort("rep end without a rep begin")
		}
		if w.rep_begin-w.rep_begin%elen != w.ua-w.ua%elen {
			return w.abort("rep block crosses microcode entries")
		}
		if !w.loaded {
			return w.abort("rep loop without a counter load")
		}
		w.cnt--
		if w.cnt > 0 {
			next = w.rep_begin
		} else {
			w.rep_begin, w.loaded = -1, false
		}
	}
	if info.end {
		w.finish(true)
		return true
	}
	if info.jsr == "RET" && jump {
		if len(w.stack) == 0 {
			if w.root.proc {
				w.finish(false)
				return true
			}
			return w.abort("ret without a calling jsr")
		}
		next = w.stack[len(w.stack)-1]
		w.base = w.bases[len(w.bases)-1]
		w.stack, w.bases = w.stack[:len(w.stack)-1], w.bases[:len(w.bases)-1]
		if len(w.phys) == 0 || w.phys[len(w.phys)-1] != next {
			return w.abort("ret cannot return to its caller: the return storage (jsr_depth %d) dropped it", w.chk.desc.jsr_depth())
		}
		w.phys = w.phys[:len(w.phys)-1]
		if next < 0 {
			w.finish(false)
			return true
		} // the caller of a called procedure
		if next-w.base >= elen {
			return w.abort("the jsr returns past the end of its entry")
		}
		w.ua = next
		w.t++
		return false
	}
	if info.jsr != "" && info.jsr != "RET" && jump {
		target, e := w.resolve(info.jsr)
		if e != "" {
			return w.abort("%s", e)
		}
		w.stack, w.bases = append(w.stack, next), append(w.bases, w.base)
		w.phys = append(w.phys, next)
		if len(w.phys) > w.chk.desc.jsr_depth() {
			w.phys = w.phys[1:]
		} // the oldest return is lost
		w.ua = target * elen
		w.base = w.ua
		w.t++
		return false
	}
	if next-w.base >= elen || next < w.base {
		return w.abort("the path runs past the end of its microcode entry without an end token, jsr or ret")
	}
	w.ua = next
	w.t++
	return false
}

func (w *walker) load(tk string) {
	rep := &w.chk.desc.Cfg.Rep
	val := strings.TrimSuffix(tk, "_"+strings.ToUpper(rep.Field))
	for k, v := range rep.Load {
		if !strings.EqualFold(k, val) {
			continue
		}
		n, e := strconv.Atoi(v)
		if e != nil {
			n = w.trial
			w.res.var_rep = true
			if strings.EqualFold(v, "operand1") {
				n = max(n, 1) // the RTL loads max(n,1): n=0 takes as long as n=1
			} else if rep.Zero != "" {
				w.res.zero_rep = true
			}
		}
		w.cnt, w.loaded = n, true
		w.res.used_ext = true
	}
}

// resolve gives the entry of a jsr target, or an error message
func (w *walker) resolve(name string) (int, string) {
	desc := w.chk.desc
	proc := name
	if desc.dec != nil {
		if j, f := desc.dec.jumps[name]; f {
			w.res.used_ext = true
			if w.root.mode == "" {
				return 0, fmt.Sprintf("dynamic jump %s outside a mode context. Declare cycles per mode", name)
			}
			p, f := j.Procs[w.root.mode]
			if !f {
				return 0, fmt.Sprintf("dynamic jump %s has no procedure for mode %s", name, w.root.mode)
			}
			proc = p
		}
	}
	k := desc.find_proc(proc)
	if k < 0 {
		return 0, "cannot find procedure " + proc
	}
	start := desc.Chunks[k].Start
	if start < 0 && strings.EqualFold(proc, desc.Cfg.BusError) {
		start = desc.berr_entry
	}
	if start < 0 {
		return 0, "procedure " + proc + " has no fixed entry"
	}
	return start, ""
}

func (w *walker) finish(terminal bool) {
	w.res.steps, w.res.terminal = w.t+1, terminal
	w.res.label = make_label(w.labels)
	if w.last_start >= 0 {
		w.res.busy_tail = max(0, w.last_end-w.t-1)
	}
	if w.last_read >= 0 {
		w.res.cap_tail = max(0, w.last_read+w.last_cap-w.t)
	}
	if w.root.entry {
		for _, t := range w.misaligned {
			w.res.errs = append(w.res.errs, fmt.Sprintf("step %d: bus transaction is not aligned to the cycle", t))
		}
	}
	if align := w.chk.align(); w.root.entry && terminal && w.res.steps%align != 0 {
		w.res.errs = append(w.res.errs, fmt.Sprintf("the path costs %d steps, not a multiple of the bus alignment (%d)", w.res.steps, align))
	}
	*w.out = append(*w.out, w.res)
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
			if Args.Report {
				chk.report(true)
			}
			return nil
		}
		chk.report(Args.Report)
		return fmt.Errorf("%s/%s (strict): %d cycle mismatches, %d check errors, %d ops without ucode. No files written",
			modname, fname, bad, len(chk.errs), desc.missing)
	}
	if Args.Report || len(chk.errs) > 0 {
		chk.report(Args.Report)
	}
	if bad != 0 && !Args.Report {
		fmt.Printf("Warning: %d paths are not cycle-accurate in %s/%s\n", bad, modname, fname)
		fmt.Printf("         See details with: jtframe ucode --report %s %s\n", modname, fname)
	}
	return nil
}
