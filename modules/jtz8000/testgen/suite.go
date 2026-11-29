package main

// Functional test suite: tests.yaml -> memory images and check files for test.v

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

// Memory map shared by all benches
const (
	CODE_START  = 0x1000
	RESET_FCW   = 0x4000 // system mode, non-segmented, interrupts disabled, flags clear
	NVI_SET     = 0xFFF0 // a write here raises NVI
	NVI_CLR     = 0xFFF2 // a write here clears NVI
	DEFAULT_ID  = 0xA5C3 // identifier read during the NVI acknowledge
	NVI_FCW_OFS = 0x18   // Zilog Fig. 7-2: NVI FCW at PSAP+0x18, PC at PSAP+0x1A
	TIMES_ANY   = 0xFFFF // times: -1, the line may run any number of times
)

// FuncTest is one entry of tests.yaml
type FuncTest struct {
	Group  string    `yaml:"group"`
	Status string    `yaml:"status"`
	Forms  []string  `yaml:"forms"`
	Note   string    `yaml:"note"`
	Mem    []MemCfg  `yaml:"mem"`
	Expect string    `yaml:"expect"`
	NVI    string    `yaml:"nvi"`
	NVIFcw *int      `yaml:"nvi_fcw"`
	PSAP   int       `yaml:"psap"`
	NVIId  *int      `yaml:"nvi_id"`
	Test   []AsmLine `yaml:"test"`
	// private
	name string
}

// MemCfg is a memory initialisation entry
type MemCfg struct {
	From int    `yaml:"from"`
	Data string `yaml:"data"`
}

// AsmLine is one source line with the checks to apply after it executes
type AsmLine struct {
	Asm   string `yaml:"asm"`
	Check string `yaml:"check"`
	Times *int   `yaml:"times"`
	Skip  bool   `yaml:"skip"`
	Halt  bool   `yaml:"halt"`
}

// Suite holds tests.yaml in file order
type Suite struct {
	tests []*FuncTest
	byname map[string]*FuncTest
	fs     *FormSet               // to check that each test contains its forms
	pats   map[FormKey]OpPattern
}

// Limits of test.v (MAXL, MAXC, MAXM in ver/z8002/inc/functest.vh)
const (
	MAX_LINES  = 256
	MAX_CHECKS = 256
	MAX_MEM    = 1024
)

// stack_ops change the stack pointer: their check must name it
var stack_ops = map[string]bool{"call": true, "calr": true, "ret": true, "iret": true,
	"push": true, "pushl": true, "pop": true, "popl": true}

var stack_reg_re = regexp.MustCompile(`@(r\d+)`)

// attach enables the form/opcode check
func (s *Suite) attach(fs *FormSet) error {
	pats, e := load_patterns(); if e!=nil { return e }
	s.fs, s.pats = fs, pats
	return nil
}

var data_directives = map[string]bool{
	"dw": true, "db": true, "dd": true, "ds": true, "org": true, "align": true,
	"equ": true, "word": true, "byte": true, "cpu": true, "supmode": true, "page": true,
}

func load_suite(fname string) (*Suite, error) {
	buf, e := os.ReadFile(fname); if e!=nil { return nil, e }
	var ms yaml.MapSlice
	e = yaml.Unmarshal(buf, &ms); if e!=nil { return nil, fmt.Errorf("%s: %w", fname, e) }
	s := &Suite{byname: make(map[string]*FuncTest)}
	for _, item := range ms {
		name, ok := item.Key.(string)
		if !ok { return nil, fmt.Errorf("%s: test names must be strings", fname) }
		raw, e := yaml.Marshal(item.Value); if e!=nil { return nil, e }
		var t FuncTest
		e = yaml.UnmarshalStrict(raw, &t); if e!=nil { return nil, fmt.Errorf("test %s: %w", name, e) }
		t.name = name
		if t.Status=="" { t.Status = "todo" }
		if t.Status!="todo" && t.Status!="done" { return nil, fmt.Errorf("test %s: status must be done or todo", name) }
		if t.Group=="" { return nil, fmt.Errorf("test %s: missing group", name) }
		if _, dup := s.byname[name]; dup { return nil, fmt.Errorf("duplicated test %s", name) }
		s.tests = append(s.tests, &t)
		s.byname[name] = &t
	}
	return s, nil
}

// select_tests returns the named tests, or all of them
func (s *Suite) select_tests(names []string) ([]*FuncTest, error) {
	if len(names)==0 { return s.tests, nil }
	var sel []*FuncTest
	for _, n := range names {
		t, ok := s.byname[n]
		if !ok { return nil, fmt.Errorf("cannot find test %s", n) }
		sel = append(sel, t)
	}
	return sel, nil
}

// done_forms returns the form keys covered by tests marked done
func (s *Suite) done_forms(fs *FormSet) (map[FormKey]bool, error) {
	done := make(map[FormKey]bool)
	for _, t := range s.tests {
		for _, ref := range t.Forms {
			k, e := fs.resolve(ref); if e!=nil { return nil, fmt.Errorf("test %s: %w", t.name, e) }
			if t.Status=="done" { done[k] = true }
		}
	}
	return done, nil
}

// coverage checks that every form has a test and returns the forms per status
func (s *Suite) coverage(fs *FormSet) (missing []FormKey, e error) {
	seen := make(map[FormKey]bool)
	for _, t := range s.tests {
		for _, ref := range t.Forms {
			k, e := fs.resolve(ref); if e!=nil { return nil, fmt.Errorf("test %s: %w", t.name, e) }
			seen[k] = true
		}
	}
	for _, k := range fs.keys {
		if !seen[k] { missing = append(missing, k) }
	}
	return missing, nil
}

// FuncGen produces the files for one test
type FuncGen struct {
	t      *FuncTest
	as     *Assembly
	img    *Image
	exec   []int // line indexes that execute
	endpc  int
	haltpc int
	src    []string
	s      *Suite
}

func (s *Suite) generate(outdir string, sel []*FuncTest) error {
	e := os.MkdirAll(outdir, 0755); if e!=nil { return e }
	var lst strings.Builder
	for _, t := range sel {
		g := &FuncGen{t: t, haltpc: 0xffff, s: s}
		e := g.build(); if e!=nil { return fmt.Errorf("test %s: %w", t.name, e) }
		e = g.img.write_hex(filepath.Join(outdir, t.name+".hex")); if e!=nil { return e }
		chk, e := g.checks(); if e!=nil { return fmt.Errorf("test %s: %w", t.name, e) }
		e = os.WriteFile(filepath.Join(outdir, t.name+".chk"), []byte(chk), 0644); if e!=nil { return e }
		todo, halt := 0, 0
		if t.Status=="todo" { todo = 1 }
		if t.Expect=="halt" { halt = 1 }
		fmt.Fprintf(&lst, "%s %d %d\n", t.name, todo, halt)
	}
	return os.WriteFile(filepath.Join(outdir, "func.lst"), []byte(lst.String()), 0644)
}

func (g *FuncGen) build() error {
	t := g.t
	if len(t.Test)==0 { return fmt.Errorf("no test lines") }
	if t.Expect!="" && t.Expect!="halt" { return fmt.Errorf("expect can only be halt") }
	g.src = []string{fmt.Sprintf("\torg %04Xh", CODE_START)}
	for _, l := range t.Test { g.src = append(g.src, indent(l.Asm)) }
	g.src = append(g.src, "done:\tjr done")
	as, e := assemble(g.src); if e!=nil { return e }
	g.as = as
	g.endpc, e = as.symbol("done"); if e!=nil { return e }
	g.img = &Image{}
	g.img.set_word(0x0002, RESET_FCW)
	g.img.set_word(0x0004, CODE_START)
	for _, m := range t.Mem {
		e := g.img.parse_mem(m.From, m.Data); if e!=nil { return e }
	}
	if t.NVI!="" {
		h, e := as.symbol(t.NVI); if e!=nil { return e }
		fcw := RESET_FCW
		if t.NVIFcw!=nil { fcw = *t.NVIFcw }
		g.img.set_word(t.PSAP+NVI_FCW_OFS, fcw)
		g.img.set_word(t.PSAP+NVI_FCW_OFS+2, h)
	}
	g.img.overlay(as.image)
	e = g.find_exec_lines(); if e!=nil { return e }
	return g.check_forms()
}

// check_forms makes sure that the test runs every form it declares
func (g *FuncGen) check_forms() error {
	if g.s==nil || g.s.fs==nil { return nil }
	var words []int
	for k, l := range g.t.Test {
		info := g.as.lines[k+1]
		if len(info.Words)>0 && (l.Halt || is_instruction(l.Asm, info)) && !l.Skip { words = append(words, info.Words[0]) }
	}
	for _, ref := range g.t.Forms {
		key, e := g.s.fs.resolve(ref); if e!=nil { return e }
		p, ok := g.s.pats[key]
		if !ok { return fmt.Errorf("form %s has no opcode pattern in handlers.tsv", key) }
		if !p.contains_form(words) { return fmt.Errorf("no instruction of the test matches form %s (%s)", key, p.handler) }
	}
	return nil
}

// stack_reg returns the stack pointer that a stack instruction changes, or ""
func stack_reg(asm string) string {
	f := strings.Fields(strings.ToLower(label_re.ReplaceAllString(asm, "")))
	if len(f)==0 || !stack_ops[f[0]] { return "" }
	if m := stack_reg_re.FindStringSubmatch(f[len(f)-1]); m!=nil && (f[0]=="push" || f[0]=="pushl" || f[0]=="pop" || f[0]=="popl") {
		return m[1]
	}
	return "r15"
}

// names_reg tells whether a check string sets register r (also through rr)
func names_reg(check, r string) bool {
	n, _ := strconv.Atoi(r[1:])
	for _, pair := range strings.Split(strings.ToLower(check), ",") {
		kv := strings.SplitN(pair, "=", 2)
		k := strings.TrimSpace(kv[0])
		if k==r || k==fmt.Sprintf("rr%d", n&^1) { return true }
	}
	return false
}

func indent(l string) string {
	if l=="" || l[0]==' ' || l[0]=='\t' || label_re.MatchString(l) { return l }
	return "\t" + l
}

// is_instruction tells instruction lines from labels and data directives
func is_instruction(l string, info AsmInfo) bool {
	if info.Bytes==0 { return false }
	body := label_re.ReplaceAllString(l, "")
	f := strings.Fields(body)
	if len(f)==0 { return false }
	return !data_directives[strings.ToLower(f[0])]
}

func (g *FuncGen) find_exec_lines() error {
	for k, l := range g.t.Test {
		info := g.as.lines[k+1]
		if l.Halt {
			if g.haltpc!=0xffff { return fmt.Errorf("only one line can have halt: true") }
			if g.t.Expect!="halt" { return fmt.Errorf("halt: true needs expect: halt") }
			g.haltpc = info.Addr
			continue
		}
		if !is_instruction(l.Asm, info) {
			if l.Check!="" { return fmt.Errorf("line %q has a check but it is not an instruction", l.Asm) }
			continue
		}
		if info.Bytes&1!=0 { return fmt.Errorf("line %q assembles to an odd number of bytes", l.Asm) }
		g.exec = append(g.exec, k)
	}
	if g.t.Expect=="halt" && g.haltpc==0xffff { return fmt.Errorf("expect: halt needs a line with halt: true") }
	return nil
}

func (g *FuncGen) times(k int) int {
	l := g.t.Test[k]
	if l.Skip { return 0 }
	if l.Times!=nil {
		if *l.Times<0 { return TIMES_ANY }
		return *l.Times
	}
	return 1
}

// checks writes the .chk file read by test.v. All numbers are hexadecimal.
//   end_pc halt_pc nvi_id nlines nchecks
//   nlines x: pc times
//   nchecks x: pc fcwmask fcw psapmask psap nmem
//              16 x (mask value)
//              nmem x (addr size value)
func (g *FuncGen) checks() (string, error) {
	st := reset_state(RESET_FCW)
	type rec struct { pc int; st State; mem []MemCheck }
	var recs []rec
	isexec := make(map[int]bool)
	for _, k := range g.exec { isexec[k] = true }
	for k, l := range g.t.Test {
		var mem []MemCheck
		if l.Check!="" {
			var e error
			mem, e = st.apply(l.Check, g.as.symbol); if e!=nil { return "", fmt.Errorf("line %q: %w", l.Asm, e) }
		}
		if isexec[k] && g.times(k)>0 && g.times(k)!=TIMES_ANY {
			if sp := stack_reg(l.Asm); sp!="" && !names_reg(l.Check, sp) {
				return "", fmt.Errorf("line %q changes %s: its check must give the new value", l.Asm, sp)
			}
		}
		if isexec[k] && g.times(k)==TIMES_ANY && l.Check!="" {
			return "", fmt.Errorf("line %q runs any number of times and cannot have checks", l.Asm)
		}
		if isexec[k] && g.times(k)>0 && g.times(k)!=TIMES_ANY {
			recs = append(recs, rec{g.as.lines[k+1].Addr, st, mem})
		} else if len(mem)>0 || (l.Check!="" && isexec[k]) {
			return "", fmt.Errorf("line %q has checks but never executes", l.Asm)
		}
	}
	nmem := 0
	for _, r := range recs { nmem += len(r.mem) }
	if len(g.exec)>MAX_LINES || len(recs)>MAX_CHECKS || nmem>MAX_MEM {
		return "", fmt.Errorf("too large for test.v: %d lines (max %d), %d checks (max %d), %d memory checks (max %d)",
			len(g.exec), MAX_LINES, len(recs), MAX_CHECKS, nmem, MAX_MEM)
	}
	id := DEFAULT_ID
	if g.t.NVIId!=nil { id = *g.t.NVIId }
	var sb strings.Builder
	fmt.Fprintf(&sb, "%X %X %X %X %X\n", g.endpc, g.haltpc, id, len(g.exec), len(recs))
	for _, k := range g.exec { fmt.Fprintf(&sb, "%X %X\n", g.as.lines[k+1].Addr, g.times(k)) }
	for _, r := range recs {
		fmt.Fprintf(&sb, "%X %X %X %X %X %X\n", r.pc, r.st.FCWMask, r.st.FCW&r.st.FCWMask, r.st.PSAPMask, r.st.PSAP, len(r.mem))
		for n := 0; n<16; n++ { fmt.Fprintf(&sb, "%X %X ", r.st.RMask[n], r.st.R[n]&r.st.RMask[n]) }
		sb.WriteString("\n")
		for _, m := range r.mem { fmt.Fprintf(&sb, "%X %X %X\n", m.Addr, m.Size, m.Value) }
	}
	return sb.String(), nil
}

// summary prints done/todo counts per group
func (s *Suite) summary(fs *FormSet) (string, error) {
	type cnt struct { done, todo int }
	groups := make(map[string]*cnt)
	var order []string
	for _, t := range s.tests {
		c, ok := groups[t.Group]
		if !ok { c = &cnt{}; groups[t.Group] = c; order = append(order, t.Group) }
		if t.Status=="done" { c.done++ } else { c.todo++ }
	}
	var sb strings.Builder
	td, tt := 0, 0
	fmt.Fprintf(&sb, "%-10s %5s %5s\n", "group", "done", "todo")
	for _, g := range order {
		fmt.Fprintf(&sb, "%-10s %5d %5d\n", g, groups[g].done, groups[g].todo)
		td += groups[g].done
		tt += groups[g].todo
	}
	fmt.Fprintf(&sb, "%-10s %5d %5d\n", "total", td, tt)
	if fs!=nil {
		done, e := s.done_forms(fs); if e!=nil { return "", e }
		missing, e := s.coverage(fs); if e!=nil { return "", e }
		fmt.Fprintf(&sb, "forms: %d total, %d done, %d without a test\n", len(fs.keys), len(done), len(missing))
		sort.Slice(missing, func(i, j int) bool { return missing[i].String()<missing[j].String() })
		for _, m := range missing { fmt.Fprintf(&sb, "  no test: %s\n", m) }
	}
	return sb.String(), nil
}
