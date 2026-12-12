/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package ucode

import (
	"fmt"
	"jotego/jtframe/common"
	"maps"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
)

// Options of one Make call. Output defaults to the YAML file name
type Options struct {
	Report, Verbose, List, GTKWave bool
	Output                         string
}

type UcOp struct {
	Name      string            `yaml:"name"`
	Op        int               `yaml:"op"`
	Mask      int               `yaml:"mask"`
	Cycles    int               `yaml:"-"`
	CyclesRaw any               `yaml:"cycles"` // an integer or a map of mode names to integers
	Ctl       map[string]string `yaml:"ctl"`
	Match     string            `yaml:"match"` // instruction word pattern (0, 1, -). The entry is assigned automatically
	Iter      int               `yaml:"iter"`  // cycles per iteration of an operand-count rep loop
	Steps     int               `yaml:"steps"` // not allowed: ops declare cycles
	// private
	decl *cyc_decl
	pat  *pattern
}

type UcRange struct {
	Name   string   `yaml:"name"`
	Values []string `yaml:"values"`
}

type UcChunk struct {
	Seq UcSeq `yaml:"seq"` // sequence of microcode instructions
	// Decoded OP instructions:
	Mnemo []string `yaml:"mnemo"` // if mnemo!=nil, the UcOp.Op field is used as Start
	// Procedures:
	Name      string `yaml:"name"`    // if name!="", this is a procedure and it uses the Start field
	Start     int    `yaml:"start"`   // ucode address at which the procedure starts
	NoAuto    bool   `yaml:"no_auto"` // only for procedures: disables automatic address assignment
	Entry     bool   `yaml:"entry"`   // the RTL also enters this procedure directly
	Cycles    int    `yaml:"-"`       // used for procedures
	CyclesRaw any    `yaml:"cycles"`  // an integer or a map of mode names to integers
	Iter      int    `yaml:"iter"`    // cycles per iteration of an operand-count rep loop
	Steps     int    `yaml:"steps"`   // cost in microcode steps, instead of cycles
	// Template procedures
	Range []UcRange `yaml:"range"` // it will generate all permutations using these variables
	// private
	cycles int
	local  map[string]string // local variables defined from the range
	decl   *cyc_decl
}

type UcDesc struct {
	Incs []string `yaml:"include"`
	Cfg  struct {
		EntryLen      int         `yaml:"entry_len"`
		Entries       int         `yaml:"entries"`
		CycleK        int         `yaml:"cycle_factor"`
		Implicit      bool        `yaml:"implicit"`
		BusError      string      `yaml:"bus_error"`
		Latch         bool        `yaml:"latch_ucode"`
		IgnoreCycles  bool        `yaml:"ignore_cycles"`     // use to indicate that cycle information is still not ready and should not be used
		PartialMnemos bool        `yaml:"partial_mnemonics"` // allow inherited groups to be narrowed to this profile
		Strict        bool        `yaml:"strict"`            // no automatic padding. Any cycle or bus error fails
		End           []string    `yaml:"end"`               // tokens that end an instruction path (default: ni, halt)
		Decode        UcDecodeCfg `yaml:"decode"`
		Modes         []UcModeSel `yaml:"modes"`
		Jumps         []UcJump    `yaml:"jumps"`
		Bus           UcBusCfg    `yaml:"bus"`
		Rep           UcRepCfg    `yaml:"rep"`
		Conds         []UcCond    `yaml:"conds"`
		JsrDepth      int         `yaml:"jsr_depth"` // return levels in the RTL (default 1)
		Rom           string      `yaml:"rom"`       // "external": the RTL instantiates the ROM
		Fields        []UcField   `yaml:"fields"`    // declared fields: fixed layout
		Flags         []string    `yaml:"flags"`     // declared one-bit signals
		Layout        string      `yaml:"layout"`    // "packed": each entry takes only its own length
		RomAw         int         `yaml:"rom_aw"`    // fixed microcode address width
		Auto          struct {    // Automatic assignment of start address to procedures
			Min int // base address at which assignment starts
			Max int // bits set to 1 can be used for automatic addressing
		} `yaml:"auto"`
	} `yaml:"config"`
	Constants map[string]string `yaml:"constants"`
	Ops       []UcOp            `yaml:"ops"`
	Chunks    []UcChunk         `yaml:"ucode"`
	// private
	missing    int
	nopad      map[int]bool // entries that fix_cycles must not pad
	berr_entry int          // first entry filled with the bus_error procedure
	dec        *decoder
	pk         *packing    // packed layout
	dict       *dictionary // rom: dict
	opts       Options
}

type UcParam struct {
	Name    string
	Values  []string
	Pos, Bw int
}

func (this *UcOp) Id() string {
	if this.Match != "" {
		return fmt.Sprintf("%-5s:%s", this.Name, this.Match)
	}
	return fmt.Sprintf("%-5s:0x%02x", this.Name, this.Op)
}

func chunk2code(mnemok, up0, opk int, id string, proc bool, code []string, used map[string]bool, desc *UcDesc) (int, error) {
	upk := 0
next_line:
	for _, each := range desc.Chunks[mnemok].Seq {
		if upk >= desc.Cfg.EntryLen {
			return 0, fmt.Errorf("ucode for %s is longer than %d steps", id, desc.Cfg.EntryLen)
		}
		each = strings.ReplaceAll(each, ",", " ")
		tokens := strings.Fields(each)
		for k, _ := range tokens {
			for { // replace all parameter, allowing a variable to reference another one
				parms := reVars.FindAllStringSubmatch(tokens[k], -1)
				if parms == nil {
					break
				}
				for j, _ := range parms {
					if len(parms[j]) != 2 {
						return 0, fmt.Errorf("Don't know how to handle line %s", each)
					}
					val := ""
					fnd := false
					parmName := parms[j][1]
					if opk != -1 { // Mnemonic chunks will use the associated OP params
						val, fnd = desc.Ops[opk].Ctl[parmName]
					}
					if !fnd && desc.Chunks[mnemok].local != nil {
						val, fnd = desc.Chunks[mnemok].local[parmName]
					}
					if !fnd { // look in global constants
						val, fnd = desc.Constants[parmName]
						if !fnd && (proc || !desc.Cfg.Implicit) {
							e := fmt.Errorf("Cannot find ucode parameter %s while parsing %s", parms[j][1], id)
							if proc {
								e = fmt.Errorf("%w\nucode procedures are limited to global constants and cannot use OP-specific parameter", e)
							}
							return 0, e
						}
					} else {
						used[parms[j][1]] = true
					}
					tokens[k] = strings.ReplaceAll(tokens[k], "${"+parms[j][1]+"}", val)
				}
			}
			// Skip lines marked with ? if the condition is nil or 0, or if it does not match an equality
			opts := strings.Split(tokens[k], "?")
			if len(opts) != 1 {
				if len(opts) > 2 {
					return 0, fmt.Errorf("Don't know how to handle multiple ? in %s", tokens[k])
				}
				whole_line := opts[1] == "*"
				val := true
				eqs := strings.Split(opts[0], "=")
				if len(eqs) == 2 && eqs[0] != eqs[1] {
					val = false // mismatched equality
				}
				if len(eqs) == 1 && (opts[0] == "" || opts[0] == "0") {
					val = false // null value or zero
				}
				if whole_line {
					if !val {
						continue next_line
					} else {
						tokens[k] = ""
					}

				} else {
					evals := strings.Split(opts[1], ":")
					if val {
						tokens[k] = evals[0]
					} else if len(evals) == 2 {
						tokens[k] = evals[1]
					} else {
						tokens[k] = ""
					}
				}
			}
			// Delete handling suffixes after variable replacement
			if strings.HasPrefix(tokens[k], "_") || strings.HasSuffix(tokens[k], "=") || strings.HasSuffix(tokens[k], "=0") {
				tokens[k] = ""
			}
			tokens[k] = strings.TrimSuffix(tokens[k], "=1")
			if reDig.MatchString(tokens[k]) {
				return 0, fmt.Errorf("Variable replacement led to an invalid signal name: %s, while parsing %s\n\t%s", tokens[k], id, each)
			}
			if strings.Count(tokens[k], "_") > 1 {
				return 0, fmt.Errorf("Only one _ is allowed in a signal name: %s, while parsing %s\n\t%s", tokens[k], id, each)
			}
		}
		if code[up0+upk] != "" {
			return 0, fmt.Errorf("Duplicated ucode at uaddress %X,%X. While parsing %s\nExisting code: %s",
				up0/desc.Cfg.EntryLen, upk, id, code[up0+upk])
		}
		// join all tokens and remove meaningless spaces
		code[up0+upk] = strings.ToUpper(reSp.ReplaceAllString(strings.TrimSpace(strings.Join(tokens, " ")), " "))
		upk++
	}
	return upk, nil
}

func (desc *UcDesc) expand_entry(opk, mnemok int, code []string) (e error) {
	used := make(map[string]bool) // used OP parameters. All parameters defined in the Op must be referenced to in the ucode template
	up0 := 0
	proc := false
	var id string
	if desc.Chunks[mnemok].Name != "" {
		up0 = desc.Chunks[mnemok].Start
		id = desc.Chunks[mnemok].Name
		proc = true
		if up0 < 0 {
			up0 = opk // used for copying a procedure to any location
			// specify -1 in the YAML, and then it can be used
			// as the bus_error procedure
			if up0 < 0 {
				return nil
			} // if opk was negative too, ignore the procedure
		}
	} else {
		up0 = desc.Ops[opk].Op
		id = desc.Ops[opk].Id()
		for each, _ := range desc.Ops[opk].Ctl {
			used[each] = false
		}
	}
	if desc.Cfg.Entries <= up0 {
		fmt.Printf("%s starts outside the allowed range (0-%d)\n", id, desc.Cfg.Entries-1)
	}
	up0 = up0 * desc.Cfg.EntryLen
	desc.Chunks[mnemok].cycles, e = chunk2code(mnemok, up0, opk, id, proc, code, used, desc)
	if e != nil {
		return e
	}
	for k, v := range used {
		if !v {
			return fmt.Errorf("Unused parameter %s in OP %s", k, id)
		}
	}
	return nil
}

func find_chunk(opName string, desc *UcDesc) (int, error) {
	ref := -1
	for k, chunk := range desc.Chunks {
		if slices.Contains(chunk.Mnemo, opName) {
			if ref != -1 {
				return -1, fmt.Errorf("Duplicated entry for mnemonic %s", opName)
			}
			ref = k
		}
	}
	return ref, nil
}

func (desc *UcDesc) find_proc(name string) int {
	name = strings.ToUpper(name)
	for k, chunk := range desc.Chunks {
		if strings.ToUpper(chunk.Name) == name {
			return k
		}
	}
	return -1
}

func chunk_templates(desc *UcDesc) {
	new := make([]UcChunk, 0)

	var local map[string]string
	var base UcChunk
	var vv []UcRange
	var rec func(string, int)

	rec = func(suffix string, i int) {
		if i == len(vv) {
			n := base
			n.Name += suffix
			n.local = make(map[string]string)
			maps.Copy(n.local, local)
			n.Range = nil
			new = append(new, n)
			return
		}
		j := 0
		for _, each := range vv[i].Values {
			local[vv[i].Name] = each
			rec(fmt.Sprintf("%s%X", suffix, j), i+1)
			j++
		}
	}
	// populate with the new procedures based on the templates
	for _, base = range desc.Chunks {
		local = make(map[string]string)
		if len(base.Range) > 0 {
			if desc.opts.Verbose {
				fmt.Printf("Expanding template for %s\n", base.Name)
			}
			vv = base.Range
			rec("", 0)
		} else {
			new = append(new, base)
		}
	}
	desc.Chunks = new
}

func expand_all(desc *UcDesc) ([]string, error) {
	missing := 0
	op_dups := make(map[int]bool) // track duplicated OPs
	code := make([]string, desc.Cfg.Entries*desc.Cfg.EntryLen)
	syntax := regexp.MustCompile("[0-1a-zA-Z][0-9a-zA-Z]*")
	// expand ucode entries with no op associated
	for k, chunk := range desc.Chunks {
		if chunk.Name == "" {
			if chunk.Mnemo == nil || len(chunk.Mnemo) == 0 {
				return nil, fmt.Errorf("dangling ucode chunk detected. Comment it out")
			}
			continue
		}
		if e := desc.expand_entry(-1, k, code); e != nil {
			return nil, e
		}
		if desc.Chunks[k].Start >= 0 {
			if desc.opts.Verbose {
				fmt.Printf("> %03X = %s (chunk)\n", desc.Chunks[k].Start, desc.Chunks[k].Name)
			}
			op_dups[desc.Chunks[k].Start] = true
		}
	}
	for opk, each := range desc.Ops {
		if _, found := op_dups[each.Op]; found {
			return nil, fmt.Errorf("Duplicated entry for op=%X (while parsing %s)", each.Op, each.Name)
		}
		if desc.opts.Verbose {
			fmt.Printf("> %03X = %s\n", each.Op, each.Name)
		}
		op_dups[each.Op] = true
		// Verify that all CTL signal names make sense
		for k, v := range each.Ctl {
			if v == "" {
				continue
			} // allow empty strings
			if !syntax.MatchString(k) {
				return nil, fmt.Errorf("Bad control signal name %s in OP %X", k, each.Op)
			}
			if !syntax.MatchString(v) {
				return nil, fmt.Errorf("Bad control values '%s' for signal %s in OP %X", v, k, each.Op)
			}
		}
		// Find a matching ucode chunk
		ref, e := find_chunk(each.Name, desc)
		if e != nil {
			return nil, e
		}
		if ref == -1 {
			fmt.Printf("Missing ucode for %s (0x%x)\n", each.Name, each.Op)
			missing++
			continue
		}
		if e = desc.expand_entry(opk, ref, code); e != nil {
			return nil, e
		}
		range_mask(desc.Cfg.Entries, each, func(opnx int) {
			src := each.Op * desc.Cfg.EntryLen
			op_dups[opnx] = true
			opnx = opnx * desc.Cfg.EntryLen
			if src == opnx {
				return
			}
			if desc.opts.Verbose {
				fmt.Printf("Copying from %X (%s) to %X\n", src, each.Name, opnx)
			}
			for line := 0; line < desc.Cfg.EntryLen; line++ {
				code[opnx+line] = code[src+line]
			}
		})
	}
	// fill unused entries with the bus_error entry
	if desc.Cfg.BusError != "" {
		if e := desc.fill_bus_error(code, op_dups); e != nil {
			return nil, e
		}
	}
	if missing > 0 {
		fmt.Printf("%d instructions lack ucode sequence\n", missing)
	}
	desc.missing = missing
	return code, nil
}

func (desc *UcDesc) fill_bus_error(code []string, op_dups map[int]bool) error {
	ref := desc.find_proc(desc.Cfg.BusError)
	if ref == -1 {
		fmt.Printf("Missing ucode for %s\n", desc.Cfg.BusError)
		return nil
	}
	desc.berr_entry = -1
	for k := 0; k < desc.Cfg.Entries; k++ {
		f, _ := op_dups[k]
		if f {
			continue
		}
		if desc.berr_entry < 0 {
			desc.berr_entry = k
		}
		if e := desc.expand_entry(k, ref, code); e != nil {
			return e
		}
		if desc.opts.Verbose {
			fmt.Printf("%X filled as bus error\n", k)
		}
	}
	return nil
}

func partial_mnemo_chunk(chunk UcChunk, op_names, defined map[string]bool) (UcChunk, bool) {
	if chunk.Name != "" || chunk.Mnemo == nil {
		return chunk, true
	}
	filtered := make([]string, 0, len(chunk.Mnemo))
	for _, each := range chunk.Mnemo {
		if op_names[each] && !defined[each] {
			filtered = append(filtered, each)
			defined[each] = true
		}
	}
	if len(filtered) == 0 {
		return chunk, false
	}
	chunk.Mnemo = filtered
	return chunk, true
}

func read_yaml(fpath string) (desc UcDesc, e error) {
	buf, e := os.ReadFile(fpath)
	if e != nil {
		return desc, e
	}
	if e = common.UnmarshalYAML(buf, &desc); e != nil {
		return desc, e
	}
	// Parse include files
	for _, each := range desc.Incs {
		fname := filepath.Join(filepath.Dir(fpath), each)
		inc, e := read_yaml(fname)
		if e != nil {
			return desc, e
		}
		// overwrite unset values with those in the include file
		if desc.Cfg.EntryLen == 0 {
			desc.Cfg.EntryLen = inc.Cfg.EntryLen
		}
		if desc.Cfg.Entries == 0 {
			desc.Cfg.Entries = inc.Cfg.Entries
		}
		if desc.Cfg.CycleK == 0 {
			desc.Cfg.CycleK = inc.Cfg.CycleK
		}
		if desc.Cfg.BusError == "" {
			desc.Cfg.BusError = inc.Cfg.BusError
		}
		if !desc.Cfg.Implicit {
			desc.Cfg.Implicit = inc.Cfg.Implicit
		}
		desc.merge_ext_cfg(&inc)
		desc.Ops = append(inc.Ops, desc.Ops...)
		var op_names, defined map[string]bool
		if desc.Cfg.PartialMnemos {
			op_names = make(map[string]bool)
			defined = make(map[string]bool)
			for _, op := range desc.Ops {
				op_names[op.Name] = true
			}
			for _, chunk := range desc.Chunks {
				for _, name := range chunk.Mnemo {
					defined[name] = true
				}
			}
		}
	next_chunk:
		for k, _ := range inc.Chunks {
			if inc.Chunks[k].Name != "" {
				cur := desc.find_proc(inc.Chunks[k].Name)
				if cur < 0 {
					desc.Chunks = append(desc.Chunks, inc.Chunks[k]) // copy it
					continue next_chunk
				}
			}
			if desc.Cfg.PartialMnemos {
				filtered, keep := partial_mnemo_chunk(inc.Chunks[k], op_names, defined)
				if keep {
					desc.Chunks = append(desc.Chunks, filtered)
				}
				continue next_chunk
			}
			// Copy it if there is no definition for any of the OPs listed
			for _, opName := range inc.Chunks[k].Mnemo {
				cur, e := find_chunk(opName, &desc)
				if e != nil {
					return desc, e
				}
				if cur != -1 {
					continue next_chunk
				}
			}
			desc.Chunks = append(desc.Chunks, inc.Chunks[k]) // copy it
		}
	}
	// expand $ values in parameters
	// parameters defined as foo: $ will become foo: foo
	for i, _ := range desc.Ops {
		for k, v := range desc.Ops[i].Ctl {
			if strings.TrimSpace(v) == "$" {
				desc.Ops[i].Ctl[k] = k
			}
		}
	}
	e = desc.parse_cycles()
	return desc, e
}

func Make(modname, fname string, opts Options) (e error) {
	if opts.Output == "" {
		opts.Output = strings.TrimSuffix(fname, ".yaml")
	}
	desc, e := read_yaml(get_ucode_path(modname, fname))
	if e != nil {
		return e
	}
	desc.opts = opts
	if desc.uses_ext() {
		defer func() {
			if e != nil {
				remove_outputs(opts.Output)
			}
		}() // no stale outputs after any error
	}
	return desc.make(modname, fname)
}

func (desc *UcDesc) make(modname, fname string) (e error) {
	opts := desc.opts
	if desc.is_packed() {
		desc.packed_defaults()
	}
	if desc.Cfg.Entries <= 0 || desc.Cfg.EntryLen <= 0 {
		return fmt.Errorf("Set non-zero values for entry_len and entries in the config section")
	}
	if e = desc.assign_patterns(opts.Verbose); e != nil {
		return e
	}
	if e = check_mnemos(desc, opts.Verbose); e != nil {
		return e
	}
	if desc.Cfg.PartialMnemos {
		if e = check_op_chunks(desc); e != nil {
			return e
		}
	}
	code, e := expand_all(desc)
	if e != nil {
		return e
	}
	bad := 0
	ext := desc.uses_ext()
	var chk *checker
	if !desc.Cfg.IgnoreCycles && !ext {
		if e = fix_cycles(code, desc, opts.Verbose); e != nil {
			return e
		}
		if bad, e = report_cycles(code, desc, opts.Report); e != nil {
			return e
		}
	}
	if ext {
		if chk, e = desc.run_checks(code); e != nil {
			return e
		}
	}
	params, e := make_params(list_unames(code)) // make parameter definitions for bus signals
	if e != nil {
		return e
	}
	out := code
	if desc.is_packed() {
		desc.pack(code)
		out = desc.pk.code
	}
	if ext {
		if e = desc.check_rom_aw(len(out)); e != nil {
			return e
		}
	}
	if desc.has_fields() {
		if params, e = desc.field_params(code); e != nil {
			return e
		}
	}
	if opts.List {
		if desc.pk != nil {
			e = desc.dump_packed_list(opts.Output)
		} else {
			e = dump_list(opts.Output, code, desc)
		}
		if e != nil {
			return e
		}
	}
	if opts.GTKWave {
		dump_gtkwave(params)
	}
	if ext {
		if e = chk.verdict(modname, fname); e != nil {
			return e
		}
	}
	if desc.is_dict() {
		if desc.dict, e = make_dict(out, params); e != nil {
			return e
		}
		if opts.Report || opts.List {
			fmt.Println(desc.dict.summary())
		}
		if opts.List {
			if f, e2 := os.OpenFile(opts.Output+".lst", os.O_APPEND|os.O_WRONLY, 0644); e2 == nil {
				fmt.Fprintf(f, "; %s\n", desc.dict.summary())
				f.Close()
			}
		}
		last := params[len(params)-1]
		if e = desc.dict.dump(opts.Output, last.Pos+last.Bw); e != nil {
			return e
		}
	} else if e = dump_ucode(opts.Output, params, out); e != nil {
		return e
	}
	romlen := len(out)
	if desc.Cfg.RomAw > 0 {
		romlen = 1 << desc.Cfg.RomAw
	} // the template takes the width from the length
	e = dump_ucrom_vh(opts.Output, desc.Cfg.Latch, desc.Cfg.EntryLen, romlen, params, desc.jsr_chunks(), desc.rom_ext(params))
	if e != nil {
		return e
	}
	seqa, tw := desc.seqa()
	if e = dump_param_vh(opts.Output, params, seqa, tw, ext); e != nil {
		return e
	}
	if desc.has_fields() {
		if e = dump_fields_vh(opts.Output, params); e != nil {
			return e
		}
	}
	if ext {
		if e = desc.dump_cfg_vh(opts.Output, params, len(out)); e != nil {
			return e
		}
		return desc.dump_dec_vh(opts.Output, params, len(out))
	}
	warn_inaccurate(bad, "instructions", modname, fname, opts.Report)
	return nil
}

// warn_inaccurate is the closing warning of both cycle checks: the legacy
// counter reports instructions, the checker reports paths
func warn_inaccurate(bad int, what, modname, fname string, report bool) {
	if bad == 0 || report {
		return
	}
	fname = strings.TrimSuffix(fname, ".yaml")
	fmt.Printf("Warning: %d %s are not cycle-accurate in %s/%s\n", bad, what, modname, fname)
	fmt.Printf("         See details with: jtframe ucode --report %s %s\n", modname, fname)
}

var reVars = regexp.MustCompile(`\${([a-zA-Z][a-zA-Z0-9_]*?)}`)
var reSp = regexp.MustCompile(` +`)
var reDig = regexp.MustCompile(`\b[0-9]`)

func get_ucode_path(module, file string) string {
	const ucode_folder = "ucode"
	return filepath.Join(os.Getenv("MODULES"), module, ucode_folder, file)
}
