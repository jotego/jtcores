/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-11-2026 */

package ucode

// Declared microcode fields. With config.fields or config.flags, the word
// layout comes from the YAML instead of from the tokens in use, so adding
// microcode never changes the RTL interface.

import (
	"fmt"
	"os"
	"regexp"
	"slices"
	"sort"
	"strings"
)

type UcField struct {
	Name   string   `yaml:"name"`
	Values []string `yaml:"values"`
	Width  int      `yaml:"width"`
}

type field_set struct {
	desc   *UcDesc
	code   []string
	flags  []string            // upper case, in order
	fields []*UcParam          // in order
	byname map[string]*UcParam // upper-case field name
	isflag map[string]bool
}

func (desc *UcDesc) has_fields() bool {
	return len(desc.Cfg.Fields) > 0 || len(desc.Cfg.Flags) > 0
}

// field_params builds the parameter list from the declarations and checks
// every token in the microcode against it
func (desc *UcDesc) field_params(code []string) ([]UcParam, error) {
	fs := &field_set{desc: desc, code: code, byname: make(map[string]*UcParam), isflag: make(map[string]bool)}
	e := fs.declare()
	if e != nil {
		return nil, e
	}
	if e = fs.check_code(); e != nil {
		return nil, e
	}
	if e = fs.check_cfg(); e != nil {
		return nil, e
	}
	return fs.layout()
}

func (fs *field_set) add_flag(name string) error {
	name = strings.ToUpper(name)
	if name == "" {
		return nil
	}
	if e := fs.check_name("Flag", name); e != nil {
		return e
	}
	low := strings.ToLower(name)
	if verilog_keywords[low] {
		return fmt.Errorf("Flag %s is a Verilog keyword", low)
	}
	ir := fs.desc.Cfg.Decode.Ir
	if ir == "" {
		ir = "ir"
	}
	if low == "uaddr" || (fs.desc.dec != nil && low == strings.ToLower(ir)) {
		return fmt.Errorf("Flag %s is reserved", low)
	}
	if fs.byname[name] != nil {
		return fmt.Errorf("%s is both a flag and a field", name)
	}
	if fs.isflag[name] {
		return nil
	}
	fs.isflag[name] = true
	fs.flags = append(fs.flags, name)
	return nil
}

func (fs *field_set) declare() error {
	cfg := &fs.desc.Cfg
	for _, f := range cfg.Fields {
		name := strings.ToUpper(f.Name)
		if e := fs.check_name("Field", name); e != nil {
			return e
		}
		if e := fs.check_reserved(name); e != nil {
			return e
		}
		if fs.byname[name] != nil {
			return fmt.Errorf("Field %s is declared twice", f.Name)
		}
		p := &UcParam{Name: name, Bw: f.Width}
		seen := make(map[string]bool)
		for _, v := range f.Values {
			v = strings.ToUpper(v)
			if e := fs.check_name("Field "+f.Name+": value", v); e != nil {
				return e
			}
			if seen[v] {
				return fmt.Errorf("Field %s: repeated value %s", f.Name, strings.ToLower(v))
			}
			if e := fs.check_auto_value(name, v); e != nil {
				return e
			}
			seen[v] = true
			p.Values = append(p.Values, v)
		}
		fs.fields = append(fs.fields, p)
		fs.byname[name] = p
	}
	for _, f := range cfg.Flags {
		if e := fs.add_flag(f); e != nil {
			return e
		}
	}
	end := cfg.End
	if end == nil {
		end = []string{"ni", "halt"}
	}
	for _, f := range end {
		if e := fs.add_flag(f); e != nil {
			return e
		}
	}
	if cfg.Rep.Begin != "" {
		if e := fs.add_flag(cfg.Rep.Begin); e != nil {
			return e
		}
		if e := fs.add_flag(cfg.Rep.End); e != nil {
			return e
		}
		fs.auto_values(cfg.Rep.Field, sorted_keys(cfg.Rep.Load))
	}
	conds := make([]string, 0, len(cfg.Conds))
	for _, c := range cfg.Conds {
		conds = append(conds, c.Name)
	}
	if len(conds) > 0 {
		fs.auto_values("if", conds)
	}
	fs.auto_values("jsr", fs.jsr_values())
	for _, p := range fs.fields {
		if len(p.Values) == 0 {
			return fmt.Errorf("Field %s has no values", p.Name)
		}
		need := clog2(len(p.Values) + 1)
		if p.Bw == 0 {
			p.Bw = need
		}
		if (1<<p.Bw)-1 < len(p.Values) {
			return fmt.Errorf("Field %s has %d values, more than its width (%d bits) holds", p.Name, len(p.Values), p.Bw)
		}
	}
	return nil
}

// auto_values appends the values a field needs, declaring it if necessary
func (fs *field_set) auto_values(name string, values []string) {
	name = strings.ToUpper(name)
	p := fs.byname[name]
	if p == nil {
		p = &UcParam{Name: name}
		fs.fields = append(fs.fields, p)
		fs.byname[name] = p
	}
	for _, v := range values {
		v = strings.ToUpper(v)
		found := false
		for _, old := range p.Values {
			found = found || old == v
		}
		if !found {
			p.Values = append(p.Values, v)
		}
	}
}

func (fs *field_set) jsr_values() []string {
	values := []string{"RET"}
	for _, j := range fs.desc.Cfg.Jumps {
		values = append(values, strings.ToUpper(j.Name))
	}
	procs := make(map[string]bool)
	for _, line := range fs.code {
		for tk := range strings.FieldsSeq(line) {
			if !strings.HasSuffix(tk, "_JSR") {
				continue
			}
			name := strings.TrimSuffix(tk, "_JSR")
			if fs.desc.find_proc(name) >= 0 {
				procs[name] = true
			}
		}
	}
	return append(values, sorted_keys(procs)...)
}

func (fs *field_set) check_token(tk, where string) error {
	tk = strings.ToUpper(tk)
	parts := strings.Split(tk, "_")
	switch len(parts) {
	case 1:
		if fs.isflag[tk] {
			return nil
		}
		if fs.byname[tk] != nil {
			return fmt.Errorf("%s: field %s needs a value (<value>_%s)", where, tk, strings.ToLower(tk))
		}
		return fmt.Errorf("%s: undeclared token %s", where, strings.ToLower(tk))
	case 2:
		p := fs.byname[parts[1]]
		if p == nil {
			return fmt.Errorf("%s: token %s uses an undeclared field %s", where, strings.ToLower(tk), strings.ToLower(parts[1]))
		}
		if slices.Contains(p.Values, parts[0]) {
			return nil
		}
		return fmt.Errorf("%s: %s is not a value of field %s", where, strings.ToLower(parts[0]), strings.ToLower(parts[1]))
	}
	return fmt.Errorf("%s: invalid token %s", where, strings.ToLower(tk))
}

func (fs *field_set) check_code() error {
	elen := fs.desc.Cfg.EntryLen
	for ua, line := range fs.code {
		for tk := range strings.FieldsSeq(line) {
			where := fmt.Sprintf("microcode %X:%X (%s)", ua/elen, ua%elen, line)
			if e := fs.check_token(tk, where); e != nil {
				return e
			}
		}
	}
	return nil
}

// check_cfg verifies the tokens that config names, used or not
func (fs *field_set) check_cfg() error {
	bus := &fs.desc.Cfg.Bus
	all := append(append(append([]string{}, bus.Start...), bus.Read...), bus.Use...)
	for _, tk := range all {
		if e := fs.check_token(tk, "config.bus"); e != nil {
			return e
		}
	}
	return nil
}

// layout places the flags first and then the fields, in declared order
func (fs *field_set) layout() ([]UcParam, error) {
	params := make([]UcParam, 0, len(fs.flags)+len(fs.fields))
	pos := 0
	for _, f := range fs.flags {
		params = append(params, UcParam{Name: f, Pos: pos, Bw: 1})
		pos++
	}
	for _, p := range fs.fields {
		p.Pos = pos
		pos += p.Bw
		params = append(params, *p)
	}
	if pos > 64 {
		return nil, fmt.Errorf("The declared fields need %d bits. The limit is 64", pos)
	}
	return params, nil
}

// field_decl declares and drives every field and flag from ucode_data
func field_decl(params []UcParam) string {
	var s strings.Builder
	for _, p := range params {
		if len(p.Values) == 0 {
			fmt.Fprintf(&s, "wire %-*s = ucode_data[%2d];\n", 22, strings.ToLower(p.Name), p.Pos)
			continue
		}
		fmt.Fprintf(&s, "wire [%2d:0] %-*s = ucode_data[%2d+:%d];\n", p.Bw-1, 15, strings.ToLower(p.Name)+"_sel", p.Pos, p.Bw)
	}
	return s.String()
}

func dump_fields_vh(fname string, params []UcParam) error {
	var s strings.Builder
	s.WriteString("// Generated by jtframe ucode. Do not edit\n")
	s.WriteString("// microcode fields, decoded from the module's ucode_data signal\n")
	s.WriteString(field_decl(params))
	return os.WriteFile(fname+"_fields.vh", []byte(s.String()), 0644)
}

// dump_bus_consts exports the timing of each bus transaction kind
func (desc *UcDesc) dump_bus_consts(s *strings.Builder) error {
	bus := &desc.Cfg.Bus
	if bus.Length == 0 {
		return nil
	}
	align := bus.Align
	if align == 0 {
		align = max(desc.Cfg.CycleK, 1)
	}
	fmt.Fprintf(s, "\n// bus transactions: steps from the first step of each one\nlocalparam BUS_ALIGN = %d", align)
	names := make(map[string]string)
	for _, tk := range bus.Start {
		kind := bus_kind_name(tk)
		if _, f := names[kind]; f {
			return fmt.Errorf("bus: two start tokens give the kind %s", kind)
		}
		names[kind] = tk
		length, capture := bus.Length, bus.Capture
		steps := make(map[string]int)
		for k, v := range bus.Steps {
			steps[strings.ToUpper(k)] = v
		}
		for key, kd := range bus.Kinds {
			if !strings.EqualFold(key, tk) {
				continue
			}
			length, capture = kd.Length, kd.Capture
			for k, v := range kd.Steps {
				steps[strings.ToUpper(k)] = v
			}
		}
		fmt.Fprintf(s, ",\n    BUS_%s_LEN = %d, BUS_%s_CAP = %d", kind, length, kind, capture)
		keys := sorted_keys(steps)
		sort.Strings(keys)
		for _, k := range keys {
			if steps[k] < 0 || steps[k] >= length {
				return fmt.Errorf("bus: step %s of %s is outside the transaction", k, tk)
			}
			fmt.Fprintf(s, ", BUS_%s_%s = %d", kind, k, steps[k])
		}
	}
	s.WriteString(";\n")
	return nil
}

func bus_kind_name(tk string) string {
	parts := strings.Split(strings.ToUpper(tk), "_")
	if len(parts) == 2 {
		return parts[0]
	}
	return strings.ToUpper(tk)
}

// ext_prefix holds the output prefix in extension mode, so that exits from
// the older code paths also remove stale outputs
var ext_prefix string

func exit_error() {
	if ext_prefix != "" {
		remove_outputs(ext_prefix)
	}
	os.Exit(1)
}

var re_ident = regexp.MustCompile(`^[A-Za-z][A-Za-z0-9]*$`)

var verilog_keywords = map[string]bool{}

func init() {
	for k := range strings.FieldsSeq(`always and assign automatic begin buf bufif0 bufif1 case casex casez cell cmos
		config deassign default defparam design disable edge else end endcase endconfig endfunction endgenerate
		endmodule endprimitive endspecify endtable endtask event for force forever fork function generate genvar
		highz0 highz1 if ifnone incdir include initial inout input instance integer join large liblist library
		localparam macromodule medium module nand negedge nmos nor noshowcancelled not notif0 notif1 or output
		parameter pmos posedge primitive pull0 pull1 pulldown pullup pulsestyle_onevent pulsestyle_ondetect rcmos
		real realtime reg release repeat rnmos rpmos rtran rtranif0 rtranif1 scalared showcancelled signed small
		specify specparam strong0 strong1 supply0 supply1 table task time tran tranif0 tranif1 tri tri0 tri1
		triand trior trireg unsigned use uwire vectored wait wand weak0 weak1 while wire wor xnor xor
		logic bit byte int shortint longint var bind class const do enum export extends final import interface
		modport package program property return static string struct typedef union unique void alias assert
		assume cover covergroup sequence chandle context cross dist expect first_match foreach forkjoin
		iff ignore_bins illegal_bins inside intersect join_any join_none local matches new null packed
		priority protected pure rand randc randcase randsequence ref solve super tagged this throughout
		timeprecision timeunit type virtual wait_order wildcard with within`) {
		verilog_keywords[k] = true
	}
}

// reserved field names would clash with generated localparams
var reserved_fields = map[string]bool{"W": true, "SEQA": true, "DEPTH": true, "AW": true, "DW": true, "NCOND": true, "ALIGN": true}

func (fs *field_set) check_reserved(name string) error {
	desc := fs.desc
	clash := reserved_fields[name]
	if desc.dec != nil {
		for _, ms := range desc.dec.sels {
			clash = clash || strings.ToUpper(ms.name) == name
			for _, m := range ms.modes {
				clash = clash || strings.ToUpper(m) == name
			}
		}
	}
	for _, c := range desc.Cfg.Conds {
		clash = clash || strings.ToUpper(c.Name) == name
	}
	if clash {
		return fmt.Errorf("Field name %s is reserved: it clashes with generated names", strings.ToLower(name))
	}
	return nil
}

// check_auto_value: declared values of jsr and if must be valid targets
func (fs *field_set) check_auto_value(field, v string) error {
	desc := fs.desc
	switch field {
	case "JSR":
		if v == "RET" || desc.find_proc(v) >= 0 {
			return nil
		}
		for _, j := range desc.Cfg.Jumps {
			if strings.EqualFold(j.Name, v) {
				return nil
			}
		}
		return fmt.Errorf("Field jsr: %s is not ret, a dynamic jump or a procedure", strings.ToLower(v))
	case "IF":
		for _, c := range desc.Cfg.Conds {
			if strings.EqualFold(c.Name, v) {
				return nil
			}
		}
		return fmt.Errorf("Field if: %s is not a condition", strings.ToLower(v))
	}
	return nil
}

func (fs *field_set) check_name(kind, name string) error {
	if !re_ident.MatchString(name) {
		return fmt.Errorf("%s %s is not a valid name: use a letter and then letters or digits", kind, strings.ToLower(name))
	}
	return nil
}
