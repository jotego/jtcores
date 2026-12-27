package main

// Timing and bus cases: cases.yaml x zilog_cycles.csv -> one memory image plus
// per-case expectations for the timing and bus benches

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"

	"gopkg.in/yaml.v2"
)

const (
	CASE_START = 0x8000 // timing/bus programs; data lives in 2000-7FFF, the stack below F000
	STEPS_PER_T = 4
	// Zilog status codes (refman Table 9-1, p232)
	ST_INTERNAL = 0x0
	ST_NVI_ACK  = 0x6
	ST_DATA     = 0x8
	ST_STACK    = 0x9
	ST_IFN      = 0xC
	ST_IF1      = 0xD
	// entry kinds in timing.lst
	KIND_NORMAL = 0
	KIND_RESET  = 1
	KIND_NVI    = 2
	// BusTr flags
	BUS_ANY_ST   = 1
	BUS_ANY_ADDR = 2
)

// CaseFile is cases.yaml
type CaseFile struct {
	Mem   []MemCfg     `yaml:"mem"`
	Cases []TimingCase `yaml:"cases"`
}

// TimingCase is a program that exercises one oracle row
type TimingCase struct {
	Form   string   `yaml:"form"`
	Cond   string   `yaml:"cond"`
	N      []int    `yaml:"n"`
	Mem    []MemCfg `yaml:"mem"`
	Before []string `yaml:"before"`
	Setup  []string `yaml:"setup"`
	Asm    string   `yaml:"asm"`
	Post   []string `yaml:"post"`
	Next   string   `yaml:"next"`
	Bus    []string `yaml:"bus"`
	Note   string   `yaml:"note"`
}

// Entry is one measurement: a case with one iteration count
type Entry struct {
	Name      string
	Kind      int
	Row       Row
	Case      *TimingCase
	N         int
	Todo      bool
	prefix    string
	srcfirst  int // index of the first source line of this entry
	srcmeas   int
	start, meas, end, next int
	measbytes int
	bus       []BusTr
}

// BusTr is one expected bus transaction
type BusTr struct {
	St, Write, Byte int
	Addr            int
	HasVal          int
	Val             int
	Flags           int // BUS_ANY_ST: any status, BUS_ANY_ADDR: any address
}

// TimingGen builds the timing/bus data
type TimingGen struct {
	rows    []Row
	fs      *FormSet
	cf      CaseFile
	done    map[FormKey]bool
	entries []*Entry
	src     []string
	as      *Assembly
	img     *Image
	memown  map[int]string
	pats    map[FormKey]OpPattern
	filter  []string // keep only entries whose name contains one of these
}

func load_cases(fname string) (CaseFile, error) {
	var cf CaseFile
	buf, e := os.ReadFile(fname); if e!=nil { return cf, e }
	e = yaml.UnmarshalStrict(buf, &cf); if e!=nil { return cf, fmt.Errorf("%s: %w", fname, e) }
	return cf, nil
}

func new_timing_gen(rows []Row, fs *FormSet, cf CaseFile, done map[FormKey]bool) *TimingGen {
	return &TimingGen{rows: rows, fs: fs, cf: cf, done: done, memown: make(map[int]string)}
}

func (tg *TimingGen) generate(outdir string) error {
	var e error
	tg.pats, e = load_patterns(); if e!=nil { return e }
	e = tg.match(); if e!=nil { return e }
	tg.apply_filter()
	e = tg.build_source(); if e!=nil { return e }
	tg.as, e = assemble(tg.src); if e!=nil { return e }
	e = tg.resolve(); if e!=nil { return e }
	e = tg.build_image(); if e!=nil { return e }
	if outdir=="" { return nil }
	e = os.MkdirAll(outdir, 0755); if e!=nil { return e }
	e = tg.img.write_hex(filepath.Join(outdir, "timing.hex")); if e!=nil { return e }
	e = os.WriteFile(filepath.Join(outdir, "timing.lst"), []byte(tg.listing()), 0644); if e!=nil { return e }
	return os.WriteFile(filepath.Join(outdir, "bus.exp"), []byte(tg.bus_listing()), 0644)
}

// match pairs every oracle row with its cases and checks that nothing is left over
func (tg *TimingGen) match() error {
	type rk struct { key FormKey; cond string }
	used := make([]bool, len(tg.cf.Cases))
	byrow := make(map[rk][]int)
	for k := range tg.cf.Cases {
		c := &tg.cf.Cases[k]
		if c.Cond=="" { c.Cond = "-" }
		if c.Form=="RESET" || c.Form=="NVI_ACK" { continue }
		key, e := tg.fs.resolve(c.Form); if e!=nil { return fmt.Errorf("case %d: %w", k, e) }
		byrow[rk{key, c.Cond}] = append(byrow[rk{key, c.Cond}], k)
	}
	var errs []string
	for _, r := range tg.rows {
		if r.is_special() {
			e := tg.add_special(r, used); if e!=nil { errs = append(errs, e.Error()) }
			continue
		}
		idx := byrow[rk{r.Key, r.Cond}]
		if len(idx)==0 { errs = append(errs, fmt.Sprintf("no case for row %d %s %s %s", r.Line, r.Mnemonic, r.Operands, r.Cond)); continue }
		for _, k := range idx {
			used[k] = true
			c := &tg.cf.Cases[k]
			e := tg.add_entries(r, c); if e!=nil { errs = append(errs, e.Error()) }
		}
	}
	for k, u := range used {
		if !u { errs = append(errs, fmt.Sprintf("case %d (%s %s) matches no oracle row", k, tg.cf.Cases[k].Form, tg.cf.Cases[k].Cond)) }
	}
	if len(errs)>0 { return fmt.Errorf("%s", strings.Join(errs, "\n")) }
	return nil
}

func (tg *TimingGen) add_special(r Row, used []bool) error {
	for k := range tg.cf.Cases {
		c := &tg.cf.Cases[k]
		if c.Form!=r.Mnemonic { continue }
		used[k] = true
		en := &Entry{Name: fmt.Sprintf("r%03d_%s", r.Line, r.Mnemonic), Row: r, Case: c}
		switch r.Mnemonic {
		case "RESET": en.Kind = KIND_RESET
		case "NVI_ACK":
			en.Kind = KIND_NVI
			en.Todo = !tg.done[FormKey{"ei", "ei %i3"}]
		}
		tg.entries = append(tg.entries, en)
		return nil
	}
	return fmt.Errorf("no case for special row %s", r.Mnemonic)
}

func (tg *TimingGen) add_entries(r Row, c *TimingCase) error {
	ns := c.N
	if r.IterVar=="-" {
		if len(ns)>0 { return fmt.Errorf("case %s has n values but row %d has no iteration term", c.Form, r.Line) }
		ns = []int{-1}
	} else if len(ns)==0 {
		return fmt.Errorf("case %s needs n values for row %d", c.Form, r.Line)
	}
	for _, n := range ns {
		en := &Entry{Row: r, Case: c, N: n, Todo: !tg.done[r.Key]}
		en.Name = fmt.Sprintf("r%03d_%s_%s_%s", r.Line, r.Mnemonic, r.Mode, r.Size)
		if r.Cond!="-" { en.Name += "_" + r.Cond }
		if n>=0 { en.Name += fmt.Sprintf("_n%d", n) }
		tg.entries = append(tg.entries, en)
	}
	return nil
}

// apply_filter keeps the entries named on the command line (case-insensitive substrings)
func (tg *TimingGen) apply_filter() {
	if len(tg.filter)==0 { return }
	var keep []*Entry
	for _, en := range tg.entries {
		for _, f := range tg.filter {
			if strings.Contains(strings.ToLower(en.Name), strings.ToLower(f)) { keep = append(keep, en); break }
		}
	}
	tg.entries = keep
}

func (en *Entry) subst(l string) string {
	l = strings.ReplaceAll(l, "{L}", en.prefix)
	if en.N>=0 { l = strings.ReplaceAll(l, "{n}", strconv.Itoa(en.N)) }
	return l
}

func (tg *TimingGen) build_source() error {
	tg.src = []string{fmt.Sprintf("\torg %04Xh", CASE_START)}
	for k, en := range tg.entries {
		en.prefix = fmt.Sprintf("c%d_", k)
		en.srcfirst = len(tg.src)
		if en.Kind==KIND_RESET {
			// reset is measured on the first instruction of the run
			tg.src = append(tg.src, en.prefix+"start:\tld r0,#0", en.prefix+"meas:\tld r0,#1", en.prefix+"end:\tjr "+en.prefix+"end")
			en.srcmeas = en.srcfirst + 1
			continue
		}
		c := en.Case
		if c.Asm=="" { return fmt.Errorf("case %s %s has no asm", c.Form, c.Cond) }
		for _, l := range c.Before { tg.src = append(tg.src, indent(en.subst(l))) }
		tg.src = append(tg.src, en.prefix+"start:")
		for _, l := range c.Setup { tg.src = append(tg.src, indent(en.subst(l))) }
		en.srcmeas = len(tg.src)
		tg.src = append(tg.src, en.prefix+"meas:\t"+en.subst(c.Asm))
		for _, l := range c.Post { tg.src = append(tg.src, indent(en.subst(l))) }
		tg.src = append(tg.src, en.prefix+"end:\tjr "+en.prefix+"end")
	}
	return nil
}

func (tg *TimingGen) resolve() error {
	for _, en := range tg.entries {
		var e error
		en.start, e = tg.as.symbol(en.prefix + "start"); if e!=nil { return e }
		en.meas, e = tg.as.symbol(en.prefix + "meas"); if e!=nil { return e }
		en.end, e = tg.as.symbol(en.prefix + "end"); if e!=nil { return e }
		en.measbytes = tg.as.lines[en.srcmeas].Bytes
		if en.measbytes==0 || en.measbytes&1!=0 { return fmt.Errorf("%s: bad measured instruction length %d", en.Name, en.measbytes) }
		en.next = en.meas + en.measbytes
		if en.Case!=nil && en.Case.Next!="" {
			en.next, e = tg.as.symbol(en.subst(en.Case.Next)); if e!=nil { return fmt.Errorf("%s: %w", en.Name, e) }
		}
		switch en.Kind {
		case KIND_NORMAL:
			e = tg.check_opcode(en); if e!=nil { return e }
			e = tg.make_bus(en); if e!=nil { return fmt.Errorf("%s: %w", en.Name, e) }
		case KIND_NVI:
			e = tg.make_bus(en); if e!=nil { return fmt.Errorf("%s: %w", en.Name, e) }
		case KIND_RESET:
			// reset reads the FCW at 0002 and the PC at 0004, then IF1 at the PC
			en.bus = []BusTr{{St: ST_DATA, Addr: 2, Flags: BUS_ANY_ST}, {St: ST_DATA, Addr: 4, Flags: BUS_ANY_ST},
				{St: ST_IF1, Addr: en.start}}
		}
	}
	return nil
}

var bus_rep_re = regexp.MustCompile(`^\*(n|\d+)$`)

// check_opcode makes sure that the measured instruction is the case's form
func (tg *TimingGen) check_opcode(en *Entry) error {
	if tg.pats==nil { return nil }
	p, ok := tg.pats[en.Row.Key]
	if !ok { return fmt.Errorf("%s: form %s has no opcode pattern", en.Name, en.Row.Key) }
	w := tg.as.lines[en.srcmeas].Words
	if len(w)==0 || !p.match(w[0]) {
		return fmt.Errorf("%s: the measured instruction %q does not match form %s (%s)", en.Name, en.Case.Asm, en.Row.Key, p.handler)
	}
	return nil
}

// make_bus derives the expected transactions of the measured instruction:
// the instruction words after the first one, the data accesses listed in
// the case, and the first word of the next instruction
func (tg *TimingGen) make_bus(en *Entry) error {
	for k := 2; k<en.measbytes; k += 2 {
		en.bus = append(en.bus, BusTr{St: ST_IFN, Addr: en.meas + k})
	}
	for _, spec := range en.Case.Bus {
		trs, e := tg.parse_bus(en, en.subst(spec)); if e!=nil { return fmt.Errorf("bus %q: %w", spec, e) }
		en.bus = append(en.bus, trs...)
	}
	en.bus = append(en.bus, BusTr{St: ST_IF1, Addr: en.next})
	return nil
}

// parse_bus reads "<kind> <b|w> <addr> [value] [*count]". Kinds: r, w (data),
// rs, ws (stack), r* (read with any status), if1 (first instruction word),
// ack (NVI acknowledge, any address: write "ack w 0")
func (tg *TimingGen) parse_bus(en *Entry, spec string) ([]BusTr, error) {
	f := strings.Fields(spec)
	if len(f)<3 { return nil, fmt.Errorf("expecting kind size address") }
	var tr BusTr
	switch f[0] {
	case "r": tr.St = ST_DATA
	case "w": tr.St, tr.Write = ST_DATA, 1
	case "rs": tr.St = ST_STACK
	case "ws": tr.St, tr.Write = ST_STACK, 1
	case "r*": tr.St, tr.Flags = ST_DATA, BUS_ANY_ST
	case "if1": tr.St = ST_IF1
	case "ack": tr.St, tr.Flags = ST_NVI_ACK, BUS_ANY_ADDR
	default: return nil, fmt.Errorf("unknown kind %s", f[0])
	}
	switch f[1] {
	case "b": tr.Byte = 1
	case "w":
	default: return nil, fmt.Errorf("size must be b or w")
	}
	a, e := tg.value(f[2]); if e!=nil { return nil, e }
	tr.Addr = a & 0xffff
	count := 1
	for _, tok := range f[3:] {
		if m := bus_rep_re.FindStringSubmatch(tok); m!=nil {
			if m[1]=="n" { count = en.N } else { count, _ = strconv.Atoi(m[1]) }
			continue
		}
		v, e := tg.value(tok); if e!=nil { return nil, e }
		tr.HasVal, tr.Val = 1, v & 0xffff
	}
	if tr.Byte==0 && tr.Addr&1!=0 { return nil, fmt.Errorf("word access at odd address") }
	var trs []BusTr
	for k := 0; k<count; k++ {
		t := tr
		step := 2
		if tr.Byte==1 { step = 1 }
		t.Addr = (tr.Addr + k*step) & 0xffff
		if k>0 { t.HasVal = 0 }
		trs = append(trs, t)
	}
	return trs, nil
}

func (tg *TimingGen) value(tok string) (int, error) {
	if v, e := parse_number(tok); e==nil { return int(v), nil }
	return tg.as.symbol(tok)
}

func (tg *TimingGen) build_image() error {
	tg.img = &Image{}
	tg.img.set_word(0x0002, RESET_FCW)
	tg.img.set_word(0x0004, CASE_START)
	e := tg.add_mem("global", tg.cf.Mem); if e!=nil { return e }
	for _, en := range tg.entries {
		if en.Kind!=KIND_NVI { continue }
		// NVI vector with PSAP=0 (refman Fig. 7-2): the handler is the case's end label
		tg.img.set_word(NVI_FCW_OFS, RESET_FCW)
		tg.img.set_word(NVI_FCW_OFS+2, en.end)
	}
	seen := make(map[*TimingCase]bool)
	for _, en := range tg.entries {
		if en.Case==nil || seen[en.Case] { continue }
		seen[en.Case] = true
		e := tg.add_mem(en.Name, en.Case.Mem); if e!=nil { return e }
	}
	for k := range tg.as.image.b {
		if tg.as.image.set[k] && tg.img.set[k] && k>=CASE_START {
			return fmt.Errorf("case data overlaps the program at %04X", k)
		}
	}
	tg.img.overlay(tg.as.image)
	return nil
}

// add_mem rejects two cases that need different data at the same address
func (tg *TimingGen) add_mem(owner string, mem []MemCfg) error {
	for _, m := range mem {
		var tmp Image
		e := tmp.parse_mem(m.From, m.Data); if e!=nil { return fmt.Errorf("%s: %w", owner, e) }
		for k := range tmp.b {
			if !tmp.set[k] { continue }
			if tg.img.set[k] && tg.img.b[k]!=tmp.b[k] {
				return fmt.Errorf("%s: data at %04X conflicts with %s", owner, k, tg.memown[k])
			}
			tg.img.b[k], tg.img.set[k] = tmp.b[k], true
			tg.memown[k] = owner
		}
	}
	return nil
}

// listing writes timing.lst, one entry per line, numbers in hexadecimal except the name:
//   name kind start meas end next expected_steps todo
func (tg *TimingGen) listing() string {
	var sb strings.Builder
	for _, en := range tg.entries {
		exp := en.Row.cycles(en.N) * STEPS_PER_T
		if en.Kind==KIND_RESET { exp = (en.Row.Fixed + 3) * STEPS_PER_T } // the reset cost includes the first IF1
		todo := 0
		if en.Todo { todo = 1 }
		fmt.Fprintf(&sb, "%s %X %X %X %X %X %X %X\n", en.Name, en.Kind, en.start, en.meas, en.end, en.next, exp, todo)
	}
	return sb.String()
}

// bus_listing writes bus.exp: for every entry, the number of transactions,
// then one line per transaction: st write byte addr hasval val flags
func (tg *TimingGen) bus_listing() string {
	var sb strings.Builder
	for _, en := range tg.entries {
		fmt.Fprintf(&sb, "%X\n", len(en.bus))
		for _, t := range en.bus {
			fmt.Fprintf(&sb, "%X %X %X %X %X %X %X\n", t.St, t.Write, t.Byte, t.Addr, t.HasVal, t.Val, t.Flags)
		}
	}
	return sb.String()
}

// report summarises the entries per status
func (tg *TimingGen) report() string {
	done, todo := 0, 0
	rows := make(map[string]bool)
	for _, en := range tg.entries {
		rows[en.Row.id()] = true
		if en.Todo { todo++ } else { done++ }
	}
	keys := make([]string, 0, len(rows))
	for k := range rows { keys = append(keys, k) }
	sort.Strings(keys)
	return fmt.Sprintf("timing: %d oracle rows, %d entries (%d done, %d todo)\n", len(keys), len(tg.entries), done, todo)
}
