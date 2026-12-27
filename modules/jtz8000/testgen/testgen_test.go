package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

const synth_csv = `mnemonic,operands,mode,size,condition,cycles_fixed,cycles_per_iter,iter_var,pdf_page,source,mame_mnemonic,mame_form,mame_cycles,note
LD,"Rd,#data",IM,w,-,7,0,-,277,refman,ld,"ld %rw3,%#w1",7,
JR,"cc,address",RA,w,taken,6,0,-,276,refman,jr,"jr %c1,%d1",6,
JR,"cc,address",RA,w,not_taken,6,0,-,276,refman,jr,"jr %c1,%d1",6,
LDM,"Rd,address,#n",DA,w,-,14,3,n,278,refman,ldm,"ldm %rw5,%a2,#%n",14,
SLL,"Rd,#n",R,w,-,13,3,"max(n,1)",280,refman,sll,"s%*l %rw2,%$3",13,
SRL,"Rd,#n",R,w,-,13,3,"max(n,1)",281,refman,srl,"s%*l %rw2,%$3",13,
DIV,"RRd,Rs",R,w,-,107,0,-,275,refman,div,"div %rl3,%rw2",107,
DIV,"RRd,Rs",R,w,div_zero,13,0,-,100,refman,div,"div %rl3,%rw2",107,
RESET,,none,w,-,9,0,-,29,datasheet,-,-,-,
`

func parse_synth(t *testing.T, txt string) ([]Row, *FormSet) {
	t.Helper()
	dir := t.TempDir()
	f := filepath.Join(dir, "c.csv")
	if e := os.WriteFile(f, []byte(txt), 0644); e!=nil { t.Fatal(e) }
	rows, fs, e := load_oracle(f)
	if e!=nil { t.Fatal(e) }
	return rows, fs
}

func TestOracleCycles(t *testing.T) {
	rows, fs := parse_synth(t, synth_csv)
	if len(fs.keys)!=6 { t.Errorf("expecting 6 forms, got %d", len(fs.keys)) }
	want := map[string][]int{ // row id -> cycles for n = 0,1,2,16
		"ldm/ldm %rw5,%a2,#%n|-": {14, 17, 20, 62},
		"sll/s%*l %rw2,%$3|-":    {16, 16, 19, 61},
		"ld/ld %rw3,%#w1|-":      {7, 7, 7, 7},
		"div/div %rl3,%rw2|div_zero": {13, 13, 13, 13},
	}
	for _, r := range rows {
		w, ok := want[r.id()]
		if !ok { continue }
		for k, n := range []int{0, 1, 2, 16} {
			if r.cycles(n)!=w[k] { t.Errorf("%s n=%d: %d cycles, expected %d", r.id(), n, r.cycles(n), w[k]) }
		}
		delete(want, r.id())
	}
	if len(want)>0 { t.Errorf("rows not found: %v", want) }
}

func TestOracleBadInput(t *testing.T) {
	bad := []string{
		strings.Replace(synth_csv, "max(n,1)", "min(n,1)", 1),
		strings.Replace(synth_csv, "mnemonic,operands", "mnemonic,operand", 1),
		strings.Replace(synth_csv, ",7,0,-,277", ",x,0,-,277", 1),
		strings.Replace(synth_csv, "14,3,n", "14,3,-", 1),
	}
	for k, txt := range bad {
		dir := t.TempDir()
		f := filepath.Join(dir, "c.csv")
		os.WriteFile(f, []byte(txt), 0644)
		if _, _, e := load_oracle(f); e==nil { t.Errorf("bad table %d accepted", k) }
	}
}

func TestResolve(t *testing.T) {
	_, fs := parse_synth(t, synth_csv)
	if _, e := fs.resolve("s%*l %rw2,%$3"); e==nil { t.Error("ambiguous form accepted") }
	k, e := fs.resolve("srl/s%*l %rw2,%$3")
	if e!=nil || k.Mnem!="srl" { t.Errorf("srl not resolved: %v %v", k, e) }
	if _, e := fs.resolve("ld %rw3,%#w1"); e!=nil { t.Error(e) }
	if _, e := fs.resolve("ld %rw3,%rw2"); e==nil { t.Error("unknown form accepted") }
}

func TestChecks(t *testing.T) {
	st := reset_state(RESET_FCW)
	syms := map[string]int{"lbl": 0x1234}
	res := func(s string) (int, error) {
		if v, ok := syms[s]; ok { return v, nil }
		return 0, os.ErrNotExist
	}
	mem, e := st.apply("r3=1234h, rh4=0ABh, rl4=$CD, rr6=12345678h, c=1, z=x, [2000h]=55AAh, b[2001h]=0AAh, l[3000h]=1, r9=lbl, r10=-1", res)
	if e!=nil { t.Fatal(e) }
	if st.R[3]!=0x1234 || st.RMask[3]!=0xffff { t.Error("r3") }
	if st.R[4]!=0xabcd || st.RMask[4]!=0xffff { t.Errorf("r4 %x %x", st.R[4], st.RMask[4]) }
	if st.R[6]!=0x1234 || st.R[7]!=0x5678 { t.Error("rr6") }
	if st.R[9]!=0x1234 { t.Error("label value") }
	if st.R[10]!=0xffff { t.Error("negative value") }
	if st.FCW&FCW_C==0 || st.FCWMask&FCW_Z!=0 { t.Error("flags") }
	if len(mem)!=3 || mem[1].Size!=1 || mem[2].Size!=4 || mem[0].Value!=0x55aa { t.Errorf("memory checks %+v", mem) }
	for _, bad := range []string{"r16=1", "rh8=1", "rr3=1", "c=2", "r1=10000h", "rh1=100h", "[2001h]=1", "q=1", "r1"} {
		s2 := reset_state(RESET_FCW)
		if _, e := s2.apply(bad, nil); e==nil { t.Errorf("%q accepted", bad) }
	}
}

func TestNumbers(t *testing.T) {
	cases := map[string]int64{"0CEh": 0xce, "0x10": 16, "$ff": 255, "%101": 5, "12": 12, "-2": -2}
	for s, v := range cases {
		got, e := parse_number(s)
		if e!=nil || got!=v { t.Errorf("%s: %d %v", s, got, e) }
	}
}

func need_asl(t *testing.T) {
	if _, e := exec.LookPath("asl"); e!=nil { t.Skip("asl not installed") }
	if _, e := exec.LookPath("p2hex"); e!=nil { t.Skip("p2hex not installed") }
}

func TestAssemble(t *testing.T) {
	need_asl(t)
	src := []string{"\torg 1000h", "start: ld r3,#1234h", "\tand r3,#0CEh", "\tldir @r1,@r2,r3", "\tiret", "\tdw 7E00h", "done:\tjr done"}
	as, e := assemble(src)
	if e!=nil { t.Fatal(e) }
	want := [][]int{nil, {0x2103, 0x1234}, {0x0703, 0x00ce}, {0xbb21, 0x0310}, {0x7b00}, nil, {0xe8ff}}
	for k, w := range want {
		if w==nil { continue }
		if len(as.lines[k].Words)!=len(w) { t.Errorf("line %d: %v", k, as.lines[k].Words); continue }
		for j := range w {
			if as.lines[k].Words[j]!=w[j] { t.Errorf("line %d word %d: %04X, expected %04X", k, j, as.lines[k].Words[j], w[j]) }
		}
	}
	if a, _ := as.symbol("done"); a!=0x1010 { t.Errorf("done at %X", a) }
	if as.image.word(0x100e)!=0x7e00 { t.Error("dw not in the image") }
	if as.image.b[0x1000]!=0x21 || as.image.b[0x1001]!=0x03 { t.Error("not big-endian") }
	if !is_instruction("\tiret", as.lines[4]) || is_instruction("\tdw 7E00h", as.lines[5]) { t.Error("is_instruction") }
}

// The timing generator must reject an oracle row without a case and a case
// without a row, and a changed row must change the expectation.
func TestTimingMatch(t *testing.T) {
	need_asl(t)
	rows, fs := parse_synth(t, synth_csv)
	cf := CaseFile{Cases: []TimingCase{
		{Form: "RESET"},
		{Form: "ld %rw3,%#w1", Asm: "ld r3,#1"},
		{Form: "jr %c1,%d1", Cond: "taken", Asm: "jr nz,{L}end", Post: []string{"ld r1,#0"}, Next: "{L}end"},
		{Form: "jr %c1,%d1", Cond: "not_taken", Asm: "jr z,{L}end", Post: []string{"ld r1,#0"}},
		{Form: "ldm %rw5,%a2,#%n", N: []int{1, 16}, Asm: "ldm r0,2000h,#{n}", Bus: []string{"r w 2000h *n"}},
		{Form: "sll/s%*l %rw2,%$3", N: []int{0, 2}, Asm: "sll r2,#{n}"},
		{Form: "srl/s%*l %rw2,%$3", N: []int{1}, Asm: "srl r2,#{n}"},
		{Form: "div %rl3,%rw2", Asm: "div rr2,r4"},
		{Form: "div %rl3,%rw2", Cond: "div_zero", Asm: "div rr2,r4"},
	}}
	tg := new_timing_gen(rows, fs, cf, map[FormKey]bool{{"ld", "ld %rw3,%#w1"}: true})
	if e := tg.generate(""); e!=nil { t.Fatal(e) }
	exp := map[string]int{}
	for _, l := range strings.Split(tg.listing(), "\n") {
		f := strings.Fields(l)
		if len(f)<7 { continue }
		var v int
		for _, c := range f[6] { v = v*16 + strings.IndexRune("0123456789ABCDEF", c) }
		exp[f[0]] = v
	}
	checks := map[string]int{"r002_LD_IM_w": 28, "r005_LDM_DA_w_n16": 4 * 62, "r006_SLL_R_w_n0": 4 * 16, "r006_SLL_R_w_n2": 4 * 19, "r010_RESET": 4 * 12, "r009_DIV_R_w_div_zero": 4 * 13}
	for n, v := range checks {
		if exp[n]!=v { t.Errorf("%s: expected steps %d, got %d (%v)", n, v, exp[n], exp) }
	}
	var ldm *Entry
	for _, en := range tg.entries {
		if en.Name=="r005_LDM_DA_w_n16" { ldm = en }
		if en.Row.Key.Mnem=="ld" && en.Todo { t.Error("ld should be done") }
		if en.Row.Key.Mnem=="div" && !en.Todo { t.Error("div should be todo") }
	}
	// ldm DA: two more instruction words, 16 reads, then the next IF1
	if ldm==nil || len(ldm.bus)!=19 || ldm.bus[1].St!=ST_IFN || ldm.bus[2].Addr!=0x2000 || ldm.bus[17].Addr!=0x201e || ldm.bus[18].St!=ST_IF1 {
		t.Errorf("ldm bus sequence: %+v", ldm)
	}
	// negative controls on the matching
	missing := cf
	missing.Cases = append([]TimingCase{}, cf.Cases[:len(cf.Cases)-1]...)
	if e := new_timing_gen(rows, fs, missing, nil).generate(""); e==nil { t.Error("a row without a case was accepted") }
	extra := cf
	extra.Cases = append(append([]TimingCase{}, cf.Cases...), TimingCase{Form: "jr %c1,%d1", Cond: "div_zero", Asm: "jr z,{L}end"})
	if e := new_timing_gen(rows, fs, extra, nil).generate(""); e==nil { t.Error("a case without a row was accepted") }
	nocount := cf
	nocount.Cases = append([]TimingCase{}, cf.Cases...)
	nocount.Cases[4].N = nil
	if e := new_timing_gen(rows, fs, nocount, nil).generate(""); e==nil { t.Error("an iteration row without n values was accepted") }
	// a changed oracle value must change the expected steps
	rows2, fs2 := parse_synth(t, strings.Replace(synth_csv, "IM,w,-,7,0", "IM,w,-,8,0", 1))
	tg2 := new_timing_gen(rows2, fs2, cf, nil)
	if e := tg2.generate(""); e!=nil { t.Fatal(e) }
	for _, en := range tg2.entries {
		if en.Name=="r002_LD_IM_w" && en.Row.cycles(en.N)*4!=32 { t.Error("the mutated row did not change the expectation") }
	}
}

// The real tables must stay consistent: every form has a functional test and
// every oracle row has a timing case.
func TestRepositoryTables(t *testing.T) {
	need_asl(t)
	root := filepath.Join("..")
	s, e := load_suite(filepath.Join(root, "ver/z8002/tests.yaml"))
	if e!=nil { t.Fatal(e) }
	rows, fs, e := load_oracle(filepath.Join(root, "ver/timing/zilog_cycles.csv"))
	if e!=nil { t.Fatal(e) }
	missing, e := s.coverage(fs)
	if e!=nil { t.Fatal(e) }
	if len(missing)>0 { t.Errorf("forms without a test: %v", missing) }
	done, e := s.done_forms(fs)
	if e!=nil { t.Fatal(e) }
	cf, e := load_cases(filepath.Join(root, "ver/timing/cases.yaml"))
	if e!=nil { t.Fatal(e) }
	if e := new_timing_gen(rows, fs, cf, done).generate(""); e!=nil { t.Fatal(e) }
	if e := s.generate(t.TempDir(), s.tests); e!=nil { t.Fatal(e) }
}

func TestOpcodePatterns(t *testing.T) {
	pats, e := load_patterns()
	if e!=nil { t.Fatal(e) }
	cases := []struct{ form FormKey; word int; ok bool }{
		{FormKey{"ld", "ld %rw3,%a1(%rw2)"}, 0x6123, true},
		{FormKey{"ld", "ld %rw3,%a1(%rw2)"}, 0x6103, false}, // DA, not X
		{FormKey{"ld", "ld %rw3,%a1"}, 0x6103, true},
		{FormKey{"jr", "jr %c1,%d1"}, 0xE8FF, true},
		{FormKey{"djnz", "djnz %rw1,%d0"}, 0xF1AB, true},
		{FormKey{"djnz", "djnz %rw1,%d0"}, 0xF12B, false}, // DBJNZ
		{FormKey{"ldm", "ldm %rw5,@%rw2,#%n"}, 0x1C21, true},
		{FormKey{"ldm", "ldm @%rw2,%rw5,#%n"}, 0x1C21, false},
		{FormKey{"sll", "s%*l %rw2,%$3"}, 0xB321, true},
		{FormKey{"ldb", "ldb %rb1,%#b1"}, 0xC112, true},
		{FormKey{"iret", "iret"}, 0x7B00, true},
	}
	for _, c := range cases {
		p, ok := pats[c.form]
		if !ok { t.Errorf("no pattern for %s", c.form); continue }
		if p.match(c.word)!=c.ok { t.Errorf("%s %04X: match=%v", c.form, c.word, !c.ok) }
	}
}

func test_suite(t *testing.T, txt string) *Suite {
	t.Helper()
	dir := t.TempDir()
	f := filepath.Join(dir, "t.yaml")
	os.WriteFile(f, []byte(txt), 0644)
	s, e := load_suite(f)
	if e!=nil { t.Fatal(e) }
	_, fs, e := load_oracle(filepath.Join("..", "ver/timing/zilog_cycles.csv"))
	if e!=nil { t.Fatal(e) }
	if e := s.attach(fs); e!=nil { t.Fatal(e) }
	return s
}

// The stack-pointer guard (review M1), the form check (S1) and the .chk format
func TestSuiteChecks(t *testing.T) {
	need_asl(t)
	bad := map[string]string{
		"sp": `a:
  group: control
  forms: [ "call %a1" ]
  test:
    - { asm: "ld r15,#0F000h", check: "r15=0F000h" }
    - { asm: "call sub" }
    - { asm: "sub: ld r0,#1", check: "r0=1" }
`,
		"push": `a:
  group: stack
  forms: [ "push @%rw2,%rw3" ]
  test:
    - { asm: "ld r2,#3000h", check: "r2=3000h" }
    - { asm: "push @r2,r2", check: "r15=0" }
`,
		"form": `a:
  group: load
  forms: [ "ld %rw3,%a1(%rw2)" ]
  test:
    - { asm: "ld r3,2000h", check: "r3=0" }
`,
	}
	for n, txt := range bad {
		s := test_suite(t, txt)
		if e := s.generate(t.TempDir(), s.tests); e==nil { t.Errorf("%s: accepted", n) }
	}
	s := test_suite(t, `a:
  group: load
  forms: [ "ld %rw3,%#w1" ]
  mem:
    - { from: 0x2000, data: "1234" }
  test:
    - { asm: "ld r3,#1234h", check: "r3=1234h, c=1, [2000h]=1234h" }
    - { asm: "ld r4,#5", check: "r4=5, r3=x", times: 2 }
    - { asm: "ld r5,#0", skip: true }
`)
	dir := t.TempDir()
	if e := s.generate(dir, s.tests); e!=nil { t.Fatal(e) }
	chk, _ := os.ReadFile(filepath.Join(dir, "a.chk"))
	want := "100C FFFF A5C3 3 2\n1000 1\n1004 2\n1008 0\n" +
		"1000 D8FC 4080 0 0 1\n0 0 0 0 0 0 FFFF 1234 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 \n2000 2 1234\n" +
		"1004 D8FC 4080 0 0 0\n0 0 0 0 0 0 0 0 FFFF 5 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 \n"
	if string(chk)!=want { t.Errorf(".chk:\n%s\nexpected:\n%s", chk, want) }
	lst, _ := os.ReadFile(filepath.Join(dir, "func.lst"))
	if string(lst)!="a 1 0\n" { t.Errorf("func.lst %q", lst) }
	hex, _ := os.ReadFile(filepath.Join(dir, "a.hex"))
	lines := strings.Split(string(hex), "\n")
	if lines[1]!="4000" || lines[2]!="1000" || lines[0x800]!="2103" || lines[0x1000]!="1234" { t.Errorf("image: %v %v %v %v", lines[1], lines[2], lines[0x800], lines[0x1000]) }
}

func TestLimits(t *testing.T) {
	need_asl(t)
	var sb strings.Builder
	sb.WriteString("a:\n  group: load\n  forms: [ \"ld %rw3,%#w1\" ]\n  test:\n")
	for k := 0; k<MAX_LINES+1; k++ { sb.WriteString("    - { asm: \"ld r3,#1\" }\n") }
	s := test_suite(t, sb.String())
	if e := s.generate(t.TempDir(), s.tests); e==nil { t.Error("a test over MAX_LINES was accepted") }
}
