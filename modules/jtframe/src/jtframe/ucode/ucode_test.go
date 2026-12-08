/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package ucode

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"testing"

	"gopkg.in/yaml.v2"
)

func Test_fix_cycles_adds_leading_idle_cycles(t *testing.T) {
	desc := UcDesc{}
	desc.Cfg.EntryLen = 16
	desc.Cfg.Entries = 1
	desc.Cfg.CycleK = 4
	desc.Ops = []UcOp{{Name: "EXEC", Op: 0, Cycles: 2}}
	code := make([]string, 16)
	code[0] = "DO NI"
	if err := fix_cycles(code, &desc, false); err != nil {
		t.Fatal(err)
	}
	if code[0] != "" || code[7] != "DO NI" {
		t.Fatalf("expected the instruction to be delayed by seven microcycles: %#v", code[:8])
	}
	if actual, _ := calc_cycles(0, code, true, &desc, nil); actual != 8 {
		t.Fatalf("expected 8 microcycles after padding, got %d", actual)
	}
}

func Test_read_yaml_partial_inherited_mnemonics(t *testing.T) {
	dir := t.TempDir()
	common := `ucode:
  - mnemo: [KEEP, SHADOW, EXTRA]
    seq: [ni]
`
	profile := `config:
  partial_mnemonics: true
include: [common.yaml]
ops:
  - { name: KEEP, op: 0x01, cycles: 1 }
  - { name: SHADOW, op: 0x02, cycles: 1 }
ucode:
  - mnemo: [SHADOW]
    seq: [halt]
`
	write_ucode_test_file(t, dir, "common.yaml", common)
	write_ucode_test_file(t, dir, "profile.yaml", profile)
	desc, err := read_yaml(filepath.Join(dir, "profile.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	if len(desc.Chunks) != 2 {
		t.Fatalf("expected local override and partial inherited group, got %d chunks", len(desc.Chunks))
	}
	if got := desc.Chunks[0].Mnemo; len(got) != 1 || got[0] != "SHADOW" {
		t.Fatalf("unexpected local mnemonic chunk: %v", got)
	}
	if got := desc.Chunks[1].Mnemo; len(got) != 1 || got[0] != "KEEP" {
		t.Fatalf("expected only the unshadowed declared mnemonic, got %v", got)
	}
}

func Test_read_yaml_partial_mnemonics_omits_empty_group(t *testing.T) {
	dir := t.TempDir()
	common := `ucode:
  - mnemo: [UNUSED]
    seq: [ni]
`
	profile := `config:
  partial_mnemonics: true
include: [common.yaml]
ops:
  - { name: OWN, op: 0x01, cycles: 1 }
`
	write_ucode_test_file(t, dir, "common.yaml", common)
	write_ucode_test_file(t, dir, "profile.yaml", profile)
	desc, err := read_yaml(filepath.Join(dir, "profile.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	if len(desc.Chunks) != 0 {
		t.Fatalf("expected filtered empty inherited group to be omitted, got %d chunks", len(desc.Chunks))
	}
}

func Test_read_yaml_nested_partial_mnemonics(t *testing.T) {
	dir := t.TempDir()
	common := `ucode:
  - mnemo: [NATIVE, MCU_ONLY]
    seq: [ni]
`
	native := `config:
  partial_mnemonics: true
include: [common.yaml]
ops:
  - { name: NATIVE, op: 0x01, cycles: 1 }
`
	derivative := `include: [native.yaml]
ops:
  - { name: EXTENSION, op: 0x02, cycles: 1 }
ucode:
  - mnemo: [EXTENSION]
    seq: [halt]
`
	write_ucode_test_file(t, dir, "common.yaml", common)
	write_ucode_test_file(t, dir, "native.yaml", native)
	write_ucode_test_file(t, dir, "derivative.yaml", derivative)
	desc, err := read_yaml(filepath.Join(dir, "derivative.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	if len(desc.Ops) != 2 || len(desc.Chunks) != 2 {
		t.Fatalf("unexpected nested include content: %d ops, %d chunks", len(desc.Ops), len(desc.Chunks))
	}
	if index, err := find_chunk("NATIVE", &desc); err != nil || index < 0 {
		t.Fatalf("could not find NATIVE chunk: %v", err)
	} else if got := desc.Chunks[index].Mnemo; len(got) != 1 || got[0] != "NATIVE" {
		t.Fatalf("native include changed its filtered mnemonic: %v", got)
	}
	if index, err := find_chunk("EXTENSION", &desc); err != nil || index < 0 {
		t.Fatalf("could not find EXTENSION chunk: %v", err)
	} else if got := desc.Chunks[index].Mnemo; len(got) != 1 || got[0] != "EXTENSION" {
		t.Fatalf("derivative mnemonic changed during nested include: %v", got)
	}
}

func Test_read_yaml_default_inherited_mnemonics_unchanged(t *testing.T) {
	dir := t.TempDir()
	common := `ucode:
  - mnemo: [KEEP, SHADOW]
    seq: [ni]
`
	profile := `include: [common.yaml]
ops:
  - { name: KEEP, op: 0x01, cycles: 1 }
  - { name: SHADOW, op: 0x02, cycles: 1 }
ucode:
  - mnemo: [SHADOW]
    seq: [halt]
`
	write_ucode_test_file(t, dir, "common.yaml", common)
	write_ucode_test_file(t, dir, "profile.yaml", profile)
	desc, err := read_yaml(filepath.Join(dir, "profile.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	if len(desc.Chunks) != 1 || len(desc.Chunks[0].Mnemo) != 1 || desc.Chunks[0].Mnemo[0] != "SHADOW" {
		t.Fatalf("default whole-group shadow behavior changed: %#v", desc.Chunks)
	}
}

func Test_check_op_chunks_requires_one_template_per_mnemonic(t *testing.T) {
	desc := UcDesc{
		Ops:    []UcOp{{Name: "A"}, {Name: "B"}},
		Chunks: []UcChunk{{Mnemo: []string{"A"}}, {Mnemo: []string{"B"}}},
	}
	if err := check_op_chunks(&desc); err != nil {
		t.Fatalf("expected a unique template for each operation, got %v", err)
	}
	desc.Chunks = desc.Chunks[:1]
	if err := check_op_chunks(&desc); err == nil {
		t.Fatal("expected a declared operation without a template to fail")
	}
	desc.Chunks = append(desc.Chunks, UcChunk{Mnemo: []string{"A"}})
	if err := check_op_chunks(&desc); err == nil {
		t.Fatal("expected duplicate mnemonic templates to fail")
	}
}

func write_ucode_test_file(t *testing.T, dir, name, contents string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(dir, name), []byte(contents), 0644); err != nil {
		t.Fatal(err)
	}
}

// Tests for the opt-in extensions. They run testdata/demo/ucode/demo.yaml,
// or a variation of it, through Make.

type ext_run struct {
	err    error
	out    string
	prefix string
}

func run_demo(t *testing.T, edit func(string) string) ext_run {
	t.Helper()
	src, e := os.ReadFile(filepath.Join("testdata", "demo", "ucode", "demo.yaml"))
	if e != nil {
		t.Fatal(e)
	}
	text := string(src)
	if edit != nil {
		text = edit(text)
		if text == string(src) {
			t.Fatal("the edit did not change the YAML")
		}
	}
	return run_yaml(t, text)
}

func run_yaml(t *testing.T, text string) ext_run {
	t.Helper()
	return run_yaml_in(t, t.TempDir(), text)
}

var test_list, test_report bool // flags for run_yaml_in

func run_yaml_in(t *testing.T, dir, text string) ext_run {
	t.Helper()
	e := os.MkdirAll(filepath.Join(dir, "demo", "ucode"), 0755)
	if e != nil {
		t.Fatal(e)
	}
	e = os.WriteFile(filepath.Join(dir, "demo", "ucode", "demo.yaml"), []byte(text), 0644)
	if e != nil {
		t.Fatal(e)
	}
	fw, e := filepath.Abs(filepath.Join("..", "..", ".."))
	if e != nil {
		t.Fatal(e)
	}
	t.Setenv("MODULES", dir)
	t.Setenv("JTFRAME", fw)
	opts := Options{Report: test_report, List: test_list, Output: filepath.Join(dir, "out")}
	r := ext_run{prefix: opts.Output}
	r.out = capture(t, func() { r.err = Make("demo", "demo.yaml", opts) })
	return r
}

func capture(t *testing.T, f func()) string {
	t.Helper()
	rd, wr, e := os.Pipe()
	if e != nil {
		t.Fatal(e)
	}
	old := os.Stdout
	os.Stdout = wr
	done := make(chan string)
	go func() {
		buf, _ := io.ReadAll(rd)
		done <- string(buf)
	}()
	f()
	os.Stdout = old
	wr.Close()
	return <-done
}

func replace_once(t *testing.T, old, new string) func(string) string {
	return func(s string) string {
		if strings.Count(s, old) != 1 {
			t.Fatalf("expected one occurrence of %q", old)
		}
		return strings.Replace(s, old, new, 1)
	}
}

func expect_fail(t *testing.T, r ext_run, msgs ...string) {
	t.Helper()
	if r.err == nil {
		t.Fatalf("expected an error. Output:\n%s", r.out)
	}
	all := r.out + r.err.Error()
	for _, m := range msgs {
		if !strings.Contains(all, m) {
			t.Errorf("missing %q in:\n%s", m, all)
		}
	}
}

func Test_parse_pattern(t *testing.T) {
	p, e := parse_pattern("10-- 0000_1111 x?X-")
	if e != nil {
		t.Fatal(e)
	}
	if p.width != 16 || p.care != 0xCFF0 || p.val != 0x80F0 || p.text != "10--00001111----" {
		t.Fatalf("bad pattern %+v", p)
	}
	if !p.matches(0xB0F5) || p.matches(0xC0F0) {
		t.Error("bad match")
	}
	if _, e = parse_pattern("10z1"); e == nil {
		t.Error("expected an error for a bad character")
	}
	a, _ := parse_pattern("1---")
	b, _ := parse_pattern("10-1")
	c, _ := parse_pattern("0---")
	d, _ := parse_pattern("1-0-")
	if !a.covers(b) || b.covers(a) || !a.overlaps(b) || a.overlaps(c) || !d.overlaps(b) || d.covers(b) || b.covers(d) {
		t.Error("bad overlap logic")
	}
}

func Test_demo_passes(t *testing.T) {
	r := run_demo(t, nil)
	if r.err != nil {
		t.Fatalf("%v\n%s", r.err, r.out)
	}
	dec, e := os.ReadFile(r.prefix + "_dec.vh")
	if e != nil {
		t.Fatal(e)
	}
	s := string(dec)
	for _, want := range []string{
		"function [5:0] demo_entry(input [15:0] ir_word);",
		"16'b1000110100000111: demo_entry = 6'h7; // NOP",
		"16'b??000001????????: demo_entry = 6'h1; // ADD",
		"default: demo_entry = 6'hB;",
		"16'b00??????0000????: amode_sel = AMODE_IM;",
		"AMODE_X: src_ua = 11'h26*11'd32; // src_x",
		"BMODE_BX: bsrc_ua = 11'h28*11'd32; // src_bx",
		"K4_CNT: cnt_const = 3'd4;",
	} {
		if !strings.Contains(s, want) {
			t.Errorf("missing %q in the decoder:\n%s", want, s)
		}
	}
	// the more specific pattern must come first in the casez
	if strings.Index(s, "// XOP") > strings.Index(s, "// ADD") {
		t.Error("XOP must precede ADD")
	}
	vh, _ := os.ReadFile(r.prefix + ".vh")
	if !strings.Contains(string(vh), "SRC_JSR:     begin jsr_en=cond_ok; jsr_ua = src_ua(ir); end") {
		t.Errorf("missing the dynamic jump in the ucode ROM file:\n%s", vh)
	}
}

func Test_legacy_has_no_decoder(t *testing.T) {
	r := run_yaml(t, `
config: { entry_len: 4, entries: 2, cycle_factor: 1 }
ops:
  - { name: NOP, op: 0, cycles: 3 }
  - { name: INC, op: 1, cycles: 2 }
ucode:
  - mnemo: [ NOP ]
    seq: [ ni ]
  - mnemo: [ INC ]
    seq: [ inc, ni ]
`)
	if r.err != nil {
		t.Fatal(r.err)
	}
	if _, e := os.Stat(r.prefix + "_dec.vh"); e == nil {
		t.Error("a legacy YAML must not make a decoder")
	}
	uc, _ := os.ReadFile(r.prefix + ".uc")
	// NOP was padded with two idle steps
	if !strings.HasPrefix(string(uc), "00\n00\n01\n") {
		t.Errorf("legacy padding changed:\n%s", uc)
	}
}

func Test_decode_ambiguous_overlap(t *testing.T) {
	r := run_demo(t, replace_once(t, "ops:\n", "ops:\n  - { name: NOP, match: \"1-11 0011 ---- 0000\", cycles: 3 }\n"))
	expect_fail(t, r, "Ambiguous decode", "SRA")
}

func Test_decode_identical_patterns(t *testing.T) {
	r := run_demo(t, replace_once(t, "ops:\n", "ops:\n  - { name: NOP, match: \"1011 0011 ---- ----\", cycles: 3 }\n"))
	expect_fail(t, r, "Ambiguous decode")
}

func Test_decode_exclusive(t *testing.T) {
	r := run_demo(t, replace_once(t, "    ir: ir\n", "    ir: ir\n    exclusive: true\n"))
	expect_fail(t, r, "Ambiguous decode", "XOP")
}

func Test_decode_op_and_match(t *testing.T) {
	r := run_demo(t, replace_once(t, "cycles: 16 }", "cycles: 16, op: 3 }"))
	expect_fail(t, r, "sets both match and op")
}

func Test_wrong_cycles_per_mode(t *testing.T) {
	r := run_demo(t, replace_once(t, "da: 10,", "da: 9,"))
	expect_fail(t, r, "ADD", "| da ", "36", "40", "1 cycle mismatches")
}

func Test_nonstrict_mismatch_is_a_warning(t *testing.T) {
	edit := func(s string) string {
		s = replace_once(t, "da: 10,", "da: 9,")(s)
		return replace_once(t, "  strict: true\n", "")(s)
	}
	r := run_demo(t, edit)
	if r.err != nil {
		t.Fatalf("non-strict mode must not fail: %v", r.err)
	}
	if !strings.Contains(r.out, "Warning: 1 paths are not cycle-accurate") {
		t.Errorf("missing warning:\n%s", r.out)
	}
}

func Test_mode_not_declared(t *testing.T) {
	r := run_demo(t, replace_once(t, "r: 4, im: 7,", "r: 4,"))
	expect_fail(t, r, "decodes mode im but declares no cycles")
}

func Test_mode_never_selected(t *testing.T) {
	r := run_demo(t, replace_once(t, "cycles: { ba: 4, bx: 5 }", "cycles: { ba: 4, bx: 5, x: 7 }"))
	expect_fail(t, r, "modes from different selectors")
	r = run_demo(t, replace_once(t, "cycles: { r: 4, im: 7, ir: 8, da: 10, x: 11 }", "cycles: { r: 4, im: 7, ir: 8, da: 10, x: 11, ba: 3 }"))
	expect_fail(t, r, "modes from different selectors")
	r = run_demo(t, replace_once(t, `match: "--00 0001`, `match: "-000 0001`))
	expect_fail(t, r, "declares mode da, which its pattern never selects")
}

func Test_jump_missing_mode(t *testing.T) {
	r := run_demo(t, replace_once(t, ", x: src_x }", " }"))
	expect_fail(t, r, "has no procedure for mode x")
}

func Test_bus_overlap(t *testing.T) {
	r := run_demo(t, replace_once(t, "    seq:\n      - src_jsr\n      - fetch_bus\n      -\n", "    seq:\n      - src_jsr\n      - fetch_bus\n      - wr_bus\n"))
	expect_fail(t, r, "ADD", "is in flight")
}

func Test_bus_overlap_across_loop_iterations(t *testing.T) {
	old := "      - rpt, add_alu\n" + strings.Repeat("      -\n", 10) + "      - loop\n"
	new := "      - rpt, add_alu, rd_bus\n" + strings.Repeat("      -\n", 6) + "      - loop\n"
	r := run_demo(t, replace_once(t, old, new))
	expect_fail(t, r, "MULT", "step 12: bus transaction starts while the one from step 4 is in flight")
}

func Test_early_capture_use(t *testing.T) {
	r := run_demo(t, replace_once(t, "    seq:\n      - src_jsr\n      - fetch_bus\n      -\n", "    seq:\n      - src_jsr\n      - fetch_bus\n      - dlatch\n"))
	expect_fail(t, r, "ADD", "before the capture step")
}

func Test_bus_tail_into_next_instruction(t *testing.T) {
	stx := "  - { name: STX, match: \"1100 0010 ---- ----\", cycles: 4 }\nucode:\n" +
		"  - mnemo: [ STX ]\n    seq:\n      - fetch_bus\n" + strings.Repeat("      -\n", 11) +
		"      - wr_bus\n      -\n      -\n      - ni\n"
	r := run_demo(t, replace_once(t, "ucode:\n", stx))
	expect_fail(t, r, "STX", "leaves one in flight for 8 steps")
}

func Test_rep_iter_mismatch(t *testing.T) {
	r := run_demo(t, replace_once(t, "0011 ---- ----\", cycles: 4, iter: 3", "0011 ---- ----\", cycles: 4, iter: 2"))
	expect_fail(t, r, "SRA", "16+8n", "16+12n")
	r = run_demo(t, replace_once(t, "0011 ---- ----\", cycles: 4, iter: 3", "0011 ---- ----\", cycles: 4"))
	expect_fail(t, r, "SRA", "16+12n")
}

func Test_rep_constant_mismatch(t *testing.T) {
	r := run_demo(t, replace_once(t, "cycles: 16 }", "cycles: 15 }"))
	expect_fail(t, r, "MULT", "60", "64")
}

func Test_rep_without_load(t *testing.T) {
	r := run_demo(t, replace_once(t, "      - k4_cnt\n", "      -\n"))
	expect_fail(t, r, "MULT", "rep loop without a counter load")
}

func Test_strict_missing_declaration(t *testing.T) {
	r := run_demo(t, replace_once(t, "    steps: 7\n", ""))
	expect_fail(t, r, "src_bx: missing cycle declaration")
}

func Test_dynamic_jump_without_modes(t *testing.T) {
	r := run_demo(t, replace_once(t, "cycles: { ba: 4, bx: 5 }", "cycles: 4"))
	expect_fail(t, r, "dynamic jump BSRC outside a mode context")
}

// Review fixes and phase 1b

func Test_default_entry_required(t *testing.T) {
	r := run_demo(t, replace_once(t, "  bus_error: berr\n", ""))
	expect_fail(t, r, "needs an error entry")
	r = run_demo(t, replace_once(t, "    ir: ir\n", "    ir: ir\n    default: nothere\n"))
	expect_fail(t, r, "default procedure nothere does not exist")
	// every entry is taken, so the bus_error copy has nowhere to go
	r = run_yaml(t, `
config: { entry_len: 4, entries: 2, cycle_factor: 1, bus_error: berr, strict: true, flags: [ inc ] }
ops:
  - { name: A, match: "0", cycles: 1 }
  - { name: B, match: "1", cycles: 1 }
ucode:
  - mnemo: [ A, B ]
    seq: [ ni ]
  - name: berr
    start: -1
    cycles: 1
    seq: [ halt ]
`)
	expect_fail(t, r, "has no entry")
}

func Test_jsr_depth(t *testing.T) {
	nest := func(s string) string {
		s = replace_once(t, "  - name: src_r\n    steps: 3\n    seq:\n      -\n      -\n      - ret_jsr\n",
			"  - name: src_r\n    steps: 3\n    seq:\n      - nst_jsr\n      -\n      - ret_jsr\n  - name: nst\n    steps: 1\n    seq:\n      - ret_jsr\n")(s)
		return s
	}
	r := run_demo(t, nest)
	expect_fail(t, r, "ret cannot return to its caller: the return storage (jsr_depth 1) dropped it")
	r = run_demo(t, func(s string) string {
		return replace_once(t, "  strict: true\n", "  strict: true\n  jsr_depth: 2\n")(nest(s))
	})
	if strings.Contains(r.out, "cannot return") {
		t.Errorf("jsr_depth 2 must allow two levels:\n%s", r.out)
	}
	r = run_demo(t, nil)
	dec, _ := os.ReadFile(r.prefix + "_dec.vh")
	if !strings.Contains(string(dec), "JSR_DEPTH = 1;") {
		t.Errorf("missing JSR_DEPTH:\n%s", dec)
	}
}

func Test_jump_named_like_procedure(t *testing.T) {
	r := run_demo(t, replace_once(t, "  - name: src_ba\n", "  - name: src\n    steps: 1\n    seq: [ ret_jsr ]\n  - name: src_ba\n"))
	expect_fail(t, r, "Dynamic jump src has the same name as a procedure")
}

func Test_field_conflict(t *testing.T) {
	r := run_demo(t, replace_once(t, "      - rpt, add_alu\n", "      - rpt, add_alu, shr_alu\n"))
	expect_fail(t, r, "two values of field ALU on one line")
}

func Test_strict_and_ignore_cycles(t *testing.T) {
	r := run_demo(t, replace_once(t, "  strict: true\n", "  strict: true\n  ignore_cycles: true\n"))
	expect_fail(t, r, "strict and ignore_cycles cannot be used together")
}

func Test_strict_failure_writes_nothing(t *testing.T) {
	dir := t.TempDir()
	src, _ := os.ReadFile(filepath.Join("testdata", "demo", "ucode", "demo.yaml"))
	r := run_yaml_in(t, dir, string(src))
	if r.err != nil {
		t.Fatal(r.err)
	}
	r = run_yaml_in(t, dir, strings.Replace(string(src), "da: 10,", "da: 9,", 1))
	expect_fail(t, r, "No files written")
	for _, ext := range []string{".uc", ".vh", "_param.vh", "_dec.vh"} {
		if _, e := os.Stat(r.prefix + ext); e == nil {
			t.Errorf("%s must not exist after a strict failure", ext)
		}
	}
}

func Test_strict_unchecked_modes(t *testing.T) {
	r := run_demo(t, replace_once(t, "ops:\n", "ops:\n  - { name: ADD, op: 0x1F, cycles: { r: 4, im: 7, ir: 8, da: 10, x: 11 } }\n"))
	expect_fail(t, r, "ADD  :0x1f: mode coverage cannot be checked")
	r = run_yaml(t, `
config:
  entry_len: 4
  entries: 4
  cycle_factor: 1
  bus_error: berr
  strict: true
  flags: [ spare ]
  modes: [ { name: m, sel: [ { mode: a, match: "0----------------------" }, { mode: b, match: "1----------------------" } ] } ]
  jumps: [ { name: go, modes: m, procs: { a: pa, b: pb } } ]
ops:
  - { name: A, match: "-----------------------", cycles: { a: 3, b: 3 } }
ucode:
  - mnemo: [ A ]
    seq: [ go_jsr, ni ]
  - { name: pa, start: 1, cycles: 1, seq: [ ret_jsr ] }
  - { name: pb, start: 2, cycles: 1, seq: [ ret_jsr ] }
  - { name: berr, start: -1, cycles: 1, seq: [ halt ] }
`)
	expect_fail(t, r, "mode coverage cannot be checked")
}

func Test_entries_power_of_two(t *testing.T) {
	r := run_demo(t, func(s string) string {
		s = replace_once(t, "  entries: 64\n", "  entries: 48\n")(s)
		return replace_once(t, "max: 63", "max: 47")(s)
	})
	expect_fail(t, r, "power of two")
}

func Test_no_jsr_token(t *testing.T) {
	r := run_yaml(t, `
config: { entry_len: 4, entries: 4, cycle_factor: 1, bus_error: berr, strict: true, flags: [ inc ] }
ops:
  - { name: A, match: "0-", cycles: 2 }
ucode:
  - mnemo: [ A ]
    seq: [ inc, ni ]
  - { name: berr, start: -1, cycles: 1, seq: [ halt ] }
`)
	if r.err != nil {
		t.Fatalf("%v\n%s", r.err, r.out)
	}
}

func Test_conditions(t *testing.T) {
	r := run_demo(t, nil)
	if r.err != nil {
		t.Fatal(r.err)
	}
	vh, _ := os.ReadFile(r.prefix + ".vh")
	dec, _ := os.ReadFile(r.prefix + "_dec.vh")
	for _, want := range []string{"wire cond_ok = ucode_cond(if_sel, ucode_conds);", "JPT_JSR:     begin jsr_en=cond_ok;",
		"RET_JSR:     begin jsr_en=cond_ok;"} {
		if !strings.Contains(string(vh), want) {
			t.Errorf("missing %q in:\n%s", want, vh)
		}
	}
	for _, want := range []string{"COND_CC = 0", "CC_IF: ucode_cond = conds[COND_CC];", "default: ucode_cond = 1'b1;"} {
		if !strings.Contains(string(dec), want) {
			t.Errorf("missing %q in:\n%s", want, dec)
		}
	}
	// a plain integer per mode means that every path costs the same
	r = run_demo(t, replace_once(t, "bx: { not_taken: 6, taken: 7 }", "bx: 6"))
	expect_fail(t, r, "CJP", "taken ", "| 24         | 28")
	r = run_demo(t, replace_once(t, "{ not_taken: 4, taken: 5 }", "{ not_taken: 4 }"))
	expect_fail(t, r, "JPC  :1001 1110 ---- ---- path taken: missing cycle declaration")
	r = run_demo(t, replace_once(t, "{ not_taken: 4, taken: 5 }", "{ not_taken: 4, taken: 5, skip: 3 }"))
	expect_fail(t, r, `declares path "skip", which no path reaches`)
	r = run_demo(t, replace_once(t, "{ not_taken: 4, taken: 5 }", "{ not_taken: 4, maybe: 5 }"))
	expect_fail(t, r, `"maybe" is neither a mode nor a path label`)
	r = run_demo(t, replace_once(t, `3: "cc_if, jpt_jsr"`, `3: cc_if`))
	expect_fail(t, r, "a condition needs a jsr on the same line")
}

func Test_condition_fork_cap(t *testing.T) {
	r := run_yaml(t, `
config:
  entry_len: 16
  entries: 4
  cycle_factor: 1
  bus_error: berr
  strict: true
  flags: [ spare ]
  conds: [ { name: cc, alt: taken } ]
ops:
  - { name: A, match: "0-", cycles: 19 }
ucode:
  - mnemo: [ A ]
    seq: [ cc_if rr_jsr, cc_if rr_jsr, cc_if rr_jsr, cc_if rr_jsr, cc_if rr_jsr,
           cc_if rr_jsr, cc_if rr_jsr, cc_if rr_jsr, cc_if rr_jsr, ni ]
  - { name: rr, start: 2, cycles: 1, seq: [ ret_jsr ] }
  - { name: berr, start: -1, cycles: 1, seq: [ halt ] }
`)
	expect_fail(t, r, "more than 256 conditional paths")
}

func Test_condition_bus_per_fork(t *testing.T) {
	// the taken path starts a transaction too early
	r := run_demo(t, replace_once(t, "seq: { len: 16, 4: fetch_bus, 15: ni }", "seq: { len: 16, 3: fetch_bus, 15: ni }"))
	expect_fail(t, r, "JPC  :1001 1110 ---- ---- path taken: step 7: bus transaction is not aligned")
}

func Test_rep_zero(t *testing.T) {
	// without the skip, n=0 runs the block once and the cost is not linear
	r := run_demo(t, replace_once(t, `1: "zero_if, srlz_jsr", `, ``))
	expect_fail(t, r, "SRL", "not linear in the count (n=0)")
	r = run_demo(t, func(s string) string {
		s = replace_once(t, `0: opnd_cnt, 1: "zero_if, srlz_jsr"`, `0: "zero_if, srlz_jsr", 1: opnd_cnt`)(s)
		return s
	})
	expect_fail(t, r, "rep.zero condition zero before a counter load")
	r = run_demo(t, replace_once(t, "      - opns_cnt\n", "      - opnd_cnt\n"))
	expect_fail(t, r, "SRA", "not linear in the count (n=0)")
}

func Test_rom_external(t *testing.T) {
	r := run_demo(t, nil)
	vh, _ := os.ReadFile(r.prefix + ".vh")
	dec, _ := os.ReadFile(r.prefix + "_dec.vh")
	if strings.Contains(string(vh), "ucode_rom") || strings.Contains(string(vh), "$readmemb") {
		t.Errorf("external ROM leaked:\n%s", vh)
	}
	if !strings.Contains(string(vh), "wire [19:0] ucode_data;") {
		t.Errorf("missing ucode_data:\n%s", vh)
	}
	if !strings.Contains(string(dec), "UCODE_AW = 11") || !strings.Contains(string(dec), "UCODE_DW = 20") {
		t.Errorf("missing ROM size:\n%s", dec)
	}
	r = run_demo(t, replace_once(t, "  rom: external", "  # rom: external"))
	vh, _ = os.ReadFile(r.prefix + ".vh")
	if !strings.Contains(string(vh), "$readmemb") {
		t.Errorf("internal ROM missing:\n%s", vh)
	}
}

func Test_bus_alignment(t *testing.T) {
	r := run_demo(t, replace_once(t, "seq: { 0: wr_bus, 12: fetch_bus", "seq: { 1: wr_bus, 12: fetch_bus"))
	expect_fail(t, r, "ST   :1100 0011 ---- ----: step 1: bus transaction is not aligned to the cycle")
	r = run_demo(t, replace_once(t, "  - { name: ST,   match: \"1100 0011 ---- ----\", cycles: 6 }", "  - { name: ST,   match: \"1100 0011 ---- ----\", steps: 24 }"))
	expect_fail(t, r, "steps is only for procedures")
	r = run_demo(t, replace_once(t, "    steps: 14\n", "    steps: 14\n    cycles: 4\n"))
	expect_fail(t, r, "srlz sets both cycles and steps")
}

func Test_mode_none(t *testing.T) {
	r := run_demo(t, nil)
	dec, _ := os.ReadFile(r.prefix + "_dec.vh")
	for _, want := range []string{"AMODE_NONE = 3'd5", "default: amode_sel = AMODE_NONE;", "default: src_ua = 11'hB*11'd32; // error entry"} {
		if !strings.Contains(string(dec), want) {
			t.Errorf("missing %q in:\n%s", want, dec)
		}
	}
}

func Test_warnings(t *testing.T) {
	r := run_demo(t, func(s string) string {
		s = replace_once(t, "    start: [ fetch_bus, rd_bus, wr_bus ]", "    start: [ fetch_bus, rd_bus, wr_bus, ack_bus ]")(s)
		return replace_once(t, "values: [ fetch, rd, wr ]", "values: [ fetch, rd, wr, ack ]")(s)
	})
	if r.err != nil {
		t.Fatal(r.err)
	}
	if !strings.Contains(r.out, "ucode warning: bus start token ack_bus never appears") {
		t.Errorf("missing warning:\n%s", r.out)
	}
	r = run_demo(t, replace_once(t, "      - rpt, add_alu\n", "      - add_alu\n"))
	if !strings.Contains(r.out, "ucode warning: entry 6 has loop without rpt") && !strings.Contains(r.out, "rep end without a rep begin") {
		t.Errorf("missing rep diagnostics:\n%s", r.out)
	}
	r = run_demo(t, replace_once(t, `15: loop, `, ``))
	if !strings.Contains(r.out, "has rpt without loop") {
		t.Errorf("missing rpt warning:\n%s", r.out)
	}
}

func Test_sorted_errors(t *testing.T) {
	r := run_demo(t, func(s string) string {
		s = replace_once(t, "da: 10,", "da: 9,")(s)
		s = replace_once(t, "    steps: 7\n", "")(s)
		return replace_once(t, "    steps: 3\n    seq:\n      -\n      -\n      - ret_jsr\n  - name: src_bx", "    seq:\n      -\n      -\n      - ret_jsr\n  - name: src_bx")(s)
	})
	var errs []string
	for line := range strings.SplitSeq(r.out, "\n") {
		if strings.HasPrefix(line, "ucode check:") {
			errs = append(errs, line)
		}
	}
	if len(errs) < 2 || !sort.StringsAreSorted(errs) {
		t.Errorf("errors must be sorted:\n%s", strings.Join(errs, "\n"))
	}
}

// Second review

const small_yaml = `
config:
  entry_len: 32
  entries: 32
  cycle_factor: 4
  bus_error: berr
  strict: true
  auto: { min: 16, max: 31 }
  fields: [ { name: bus, values: [ fetch, rd ] } ]
  bus: { start: [ fetch_bus, rd_bus ], read: [ fetch_bus, rd_bus ], use: [ ni ], length: 12, capture: 9 }
ops:
%OPS%
ucode:
  - { name: reset, start: 0, no_auto: true, cycles: 3, seq: [ fetch_bus, "", "", "", "", "", "", "", "", "", "", ni ] }
  - { name: berr, start: -1, cycles: 1, seq: [ "", "", "", halt ] }
  - { name: tail, cycles: 3, seq: [ fetch_bus, "", "", "", "", "", "", "", "", "", "", ni ] }
%UCODE%
`

func run_small(t *testing.T, ops, ucode string) ext_run {
	t.Helper()
	return run_yaml(t, strings.Replace(strings.Replace(small_yaml, "%OPS%", ops, 1), "%UCODE%", ucode, 1))
}

func Test_goto_chain_at_depth_1(t *testing.T) {
	// op -> parta -> tail never returns: a goto chain needs no return storage
	r := run_small(t, `  - { name: LONG, match: "0001 ----", cycles: 5 }`, `
  - mnemo: [ LONG ]
    seq: [ "", "", "", parta_jsr ]
  - { name: parta, cycles: 4, seq: [ "", "", "", tail_jsr ] }`)
	if r.err != nil {
		t.Fatalf("a goto chain must pass at jsr_depth 1: %v\n%s", r.err, r.out)
	}
	// a real nested call loses its return address at depth 1
	r = run_small(t, `  - { name: NEST, match: "0001 ----", cycles: 5 }`, `
  - mnemo: [ NEST ]
    seq: [ outer_jsr, "", "", "", "", "", "", "", fetch_bus, "", "", "", "", "", "", "", "", "", "", ni ]
  - { name: outer, steps: 3, seq: [ inner_jsr, "", ret_jsr ] }
  - { name: inner, steps: 1, seq: [ ret_jsr ] }`)
	expect_fail(t, r, "NEST", "ret cannot return to its caller")
}

func Test_bus_kinds(t *testing.T) {
	kinds := func(k string) func(string) string {
		return replace_once(t, "    capture: 9\n", "    capture: 9\n    kinds: { "+k+" }\n")
	}
	r := run_demo(t, kinds("wr_bus: { length: 16, capture: 9 }"))
	expect_fail(t, r, "ST   :1100 0011 ---- ----: step 12: bus transaction starts while the one from step 0 is in flight (length 16)")
	r = run_demo(t, kinds("rd_bus: { length: 12, capture: 11 }"))
	expect_fail(t, r, "before the capture step (11)")
	r = run_demo(t, kinds("fetch_bus: { length: 16, capture: 9 }"))
	expect_fail(t, r, "leaves one in flight for 4 steps")
	r = run_demo(t, kinds("ack_bus: { length: 40, capture: 30 }"))
	expect_fail(t, r, "kind ack_bus is not a start token")
	r = run_demo(t, kinds("rd_bus: { length: 12, capture: 5 }"))
	if r.err != nil {
		t.Fatalf("an earlier capture must pass: %v\n%s", r.err, r.out)
	}
}

func Test_entry_cost_alignment(t *testing.T) {
	r := run_demo(t, replace_once(t, "    cycles: 3\n    seq: &fetch_ni\n", "    steps: 13\n    seq:\n      -\n      - fetch_bus\n"+strings.Repeat("      -\n", 10)+"      - ni\n  - name: dummy\n    cycles: 3\n    seq: &fetch_ni\n"))
	expect_fail(t, r, "reset: the path costs 13 steps, not a multiple of the bus alignment (4)")
}

func Test_zero_test_on_load_line(t *testing.T) {
	r := run_demo(t, replace_once(t, `0: opnd_cnt, 1: "zero_if, srlz_jsr"`, `0: "opnd_cnt, zero_if, srlz_jsr"`))
	expect_fail(t, r, "the rep.zero test cannot share its line with the counter load")
}

func Test_end_with_jsr(t *testing.T) {
	r := run_small(t, `  - { name: X, match: "0001 ----", cycles: 3 }`, `
  - mnemo: [ X ]
    seq: [ fetch_bus, "", "", "", "", "", "", "", "", "", "", "ni, tail_jsr" ]`)
	expect_fail(t, r, "an end token cannot share its line with a jsr or a condition")
}

func Test_strict_operand_needs_zero(t *testing.T) {
	r := run_demo(t, replace_once(t, "    zero: zero\n", ""))
	expect_fail(t, r, "rep: operand load opnd needs rep.zero, or use operand1")
}

func Test_outputs_removed_on_any_error(t *testing.T) {
	dir := t.TempDir()
	src, _ := os.ReadFile(filepath.Join("testdata", "demo", "ucode", "demo.yaml"))
	r := run_yaml_in(t, dir, string(src))
	if r.err != nil {
		t.Fatal(r.err)
	}
	bad := strings.Replace(string(src), "ops:\n", "ops:\n  - { name: NOP, match: \"1011 0011 ---- ----\", cycles: 3 }\n", 1)
	r = run_yaml_in(t, dir, bad)
	expect_fail(t, r, "Ambiguous decode")
	for _, ext := range []string{".uc", ".vh", "_param.vh", "_dec.vh"} {
		if _, e := os.Stat(r.prefix + ext); e == nil {
			t.Errorf("%s must be removed after an error", ext)
		}
	}
}

func Test_explicit_entry(t *testing.T) {
	r := run_demo(t, replace_once(t, "  - name: srlz\n", "  - name: srlz\n    entry: true\n"))
	expect_fail(t, r, "srlz: step 2: bus transaction is not aligned", "srlz: the path costs 14 steps")
}

func Test_fork_cap_reported_once(t *testing.T) {
	r := run_yaml(t, `
config:
  entry_len: 16
  entries: 4
  cycle_factor: 1
  bus_error: berr
  strict: true
  flags: [ spare ]
  conds: [ { name: cc, alt: taken } ]
ops:
  - { name: A, match: "0-", cycles: 19 }
ucode:
  - mnemo: [ A ]
    seq: [ cc_if rr_jsr, cc_if rr_jsr, cc_if rr_jsr, cc_if rr_jsr, cc_if rr_jsr,
           cc_if rr_jsr, cc_if rr_jsr, cc_if rr_jsr, cc_if rr_jsr, ni ]
  - { name: rr, start: 2, cycles: 1, seq: [ ret_jsr ] }
  - { name: berr, start: -1, cycles: 1, seq: [ halt ] }
`)
	expect_fail(t, r, "more than 256 conditional paths")
	if n := strings.Count(r.out, "more than 256 conditional paths"); n != 1 {
		t.Errorf("reported %d times", n)
	}
}

// Declared fields

func read_out(t *testing.T, r ext_run, ext string) string {
	t.Helper()
	buf, e := os.ReadFile(r.prefix + ext)
	if e != nil {
		t.Fatalf("%v\n%s", e, r.out)
	}
	return string(buf)
}

func Test_fields_demo(t *testing.T) {
	r := run_demo(t, nil)
	if r.err != nil {
		t.Fatalf("%v\n%s", r.err, r.out)
	}
	par, vh, fields, dec := read_out(t, r, "_param.vh"), read_out(t, r, ".vh"), read_out(t, r, "_fields.vh"), read_out(t, r, "_dec.vh")
	for _, want := range []string{"SUB_ALU = 4'd3", "WR_BUS = 3'd3", "RET_JSR = 4'd1", "CC_IF = 2'd1", "OPNS_CNT = 2'd3",
		"ALU_W                = 4;", "JSR_W                = 4;", "IF_W                 = 2;", "CNT_W                = 2;", "BUS_W                = 3;"} {
		if !strings.Contains(par, want) {
			t.Errorf("missing %q in _param.vh:\n%s", want, par)
		}
	}
	if !strings.HasSuffix(par, "\n") {
		t.Error("_param.vh must end with a newline in extension mode")
	}
	for _, want := range []string{"wire [ 3:0] alu_sel         = ucode_data[", "wire rpt ", "wire loop ", "wire [ 1:0] cnt_sel", "wire [ 1:0] if_sel"} {
		if !strings.Contains(vh, want) {
			t.Errorf("missing %q in .vh:\n%s", want, vh)
		}
		if !strings.Contains(fields, want) {
			t.Errorf("missing %q in _fields.vh:\n%s", want, fields)
		}
	}
	if strings.Contains(vh, "assign alu_sel") || strings.Contains(fields, "ucode_rom") {
		t.Error("fields must be declared, not assigned")
	}
	for _, want := range []string{"BUS_ALIGN = 4", "BUS_FETCH_LEN = 12, BUS_FETCH_CAP = 9, BUS_FETCH_WAIT = 5", "UCODE_DW = 20"} {
		if !strings.Contains(dec, want) {
			t.Errorf("missing %q in _dec.vh:\n%s", want, dec)
		}
	}
}

func Test_fields_unused_value_kept(t *testing.T) {
	// MULT holds the only add_alu: the field keeps its width and every value
	r := run_demo(t, replace_once(t, "      - rpt, add_alu\n", "      - rpt\n"))
	if r.err != nil {
		t.Fatalf("%v\n%s", r.err, r.out)
	}
	par, vh := read_out(t, r, "_param.vh"), read_out(t, r, ".vh")
	if !strings.Contains(par, "ADD_ALU = 4'd1") || !strings.Contains(vh, "wire [ 3:0] alu_sel") {
		t.Errorf("the alu field changed:\n%s\n%s", par, vh)
	}
}

func Test_fields_undeclared_token(t *testing.T) {
	r := run_demo(t, replace_once(t, "      - rpt, add_alu\n", "      - rpt, add_alu, wrg\n"))
	expect_fail(t, r, "undeclared token wrg")
	r = run_demo(t, replace_once(t, "      - rpt, add_alu\n", "      - rpt, xor_alu\n"))
	expect_fail(t, r, "xor is not a value of field alu")
	r = run_demo(t, replace_once(t, "      - rpt, add_alu\n", "      - rpt, add_foo\n"))
	expect_fail(t, r, "token add_foo uses an undeclared field foo")
	r = run_demo(t, replace_once(t, "    start: [ fetch_bus, rd_bus, wr_bus ]", "    start: [ fetch_bus, rd_bus, wr_bus, ack_bus ]"))
	expect_fail(t, r, "config.bus: ack is not a value of field bus")
	for _, ext := range []string{".uc", ".vh", "_param.vh", "_dec.vh"} {
		if _, e := os.Stat(r.prefix + ext); e == nil {
			t.Errorf("%s written after a field error", ext)
		}
	}
}

func Test_fields_width_overflow(t *testing.T) {
	r := run_demo(t, replace_once(t, "values: [ add, shr, sub ], width: 4", "values: [ add, shr, sub ], width: 1"))
	expect_fail(t, r, "Field ALU has 3 values, more than its width (1 bits) holds")
	r = run_demo(t, replace_once(t, "{ name: jsr, width: 4 }", "{ name: jsr, width: 2 }"))
	expect_fail(t, r, "Field JSR has 5 values")
	r = run_demo(t, replace_once(t, "  flags: [ dlatch ]", "  flags: [ dlatch, alu ]"))
	expect_fail(t, r, "ALU is both a flag and a field")
}

func Test_fields_auto_rep_and_cond(t *testing.T) {
	// rep and condition fields exist before any instruction uses them
	r := run_yaml(t, `
config:
  entry_len: 4
  entries: 4
  cycle_factor: 1
  bus_error: berr
  conds: [ { name: cc, alt: taken }, { name: zero, alt: skip } ]
  rep: { begin: rpt, end: loop, field: cnt, load: { k8: 8, opnd: operand }, zero: zero }
  fields: [ { name: alu, values: [ add ] } ]
ops:
  - { name: A, match: "0-", cycles: 2 }
ucode:
  - mnemo: [ A ]
    seq: [ add_alu, ni ]
  - { name: berr, start: -1, cycles: 1, seq: [ halt ] }
`)
	if r.err != nil {
		t.Fatalf("%v\n%s", r.err, r.out)
	}
	vh, par, dec := read_out(t, r, ".vh"), read_out(t, r, "_param.vh"), read_out(t, r, "_dec.vh")
	for _, want := range []string{"wire rpt ", "wire loop ", "wire [ 1:0] cnt_sel", "wire [ 1:0] if_sel", "wire [ 0:0] jsr_sel"} {
		if !strings.Contains(vh, want) {
			t.Errorf("missing %q in .vh:\n%s", want, vh)
		}
	}
	for _, want := range []string{"K8_CNT = 2'd1", "OPND_CNT = 2'd2", "ZERO_IF = 2'd2", "RET_JSR = 1'd1", "CNT_W", "IF_W", "JSR_W"} {
		if !strings.Contains(par, want) {
			t.Errorf("missing %q in _param.vh:\n%s", want, par)
		}
	}
	if !strings.Contains(dec, "K8_CNT: cnt_const = 4'd8;") || !strings.Contains(dec, "ZERO_IF: ucode_cond") {
		t.Errorf("rep/cond helpers missing:\n%s", dec)
	}
}

func Test_bus_kind_steps(t *testing.T) {
	kinds := replace_once(t, "    steps: { wait: 5 }    # exported as BUS_<KIND>_WAIT\n",
		"    steps: { wait: 5 }\n    kinds: { rd_bus: { length: 12, capture: 9, steps: { wait: 6, ds: 4 } } }\n")
	r := run_demo(t, kinds)
	if r.err != nil {
		t.Fatalf("%v\n%s", r.err, r.out)
	}
	dec := read_out(t, r, "_dec.vh")
	if !strings.Contains(dec, "BUS_RD_LEN = 12, BUS_RD_CAP = 9, BUS_RD_DS = 4, BUS_RD_WAIT = 6") {
		t.Errorf("bad kind steps:\n%s", dec)
	}
	r = run_demo(t, replace_once(t, "    steps: { wait: 5 }", "    steps: { wait: 12 }"))
	expect_fail(t, r, "step WAIT of fetch_bus is outside the transaction")
}

func Test_param_newline(t *testing.T) {
	legacy := `
config: { entry_len: 4, entries: 2, cycle_factor: 1 }
ops:
  - { name: NOP, op: 0, cycles: 1 }
  - { name: INC, op: 1, cycles: 2 }
ucode:
  - mnemo: [ NOP ]
    seq: [ ni ]
  - mnemo: [ INC ]
    seq: [ inc_alu, ni ]
`
	r := run_yaml(t, legacy)
	par := read_out(t, r, "_param.vh")
	if strings.HasSuffix(par, "\n") || strings.Contains(par, "_W ") {
		t.Errorf("legacy _param.vh changed:\n%q", par)
	}
	r = run_yaml(t, strings.Replace(legacy, "cycle_factor: 1 }", "cycle_factor: 1, jsr_depth: 1 }", 1))
	if r.err != nil {
		t.Fatalf("%v\n%s", r.err, r.out)
	}
	if par = read_out(t, r, "_param.vh"); !strings.HasSuffix(par, "\n") {
		t.Errorf("extension _param.vh needs a final newline:\n%q", par)
	}
}

// Declared fields, second review

func Test_rep_width(t *testing.T) {
	r := run_demo(t, nil)
	dec := read_out(t, r, "_dec.vh")
	if !strings.Contains(dec, "localparam CNT_VAL_W = 3;") || !strings.Contains(dec, "function [2:0] cnt_const(") {
		t.Errorf("missing the counter width:\n%s", dec)
	}
	r = run_demo(t, replace_once(t, "load: { k4: 4,", "load: { k4: 16,"))
	expect_fail(t, r, "rep: constant 16 for k4 does not fit in rep.width (3 bits)")
	r = run_demo(t, replace_once(t, "    width: 3      # counter constants: CNT_VAL_W\n", ""))
	expect_fail(t, r, "rep: declare width in strict mode")
}

func Test_strict_needs_fields(t *testing.T) {
	r := run_demo(t, func(s string) string {
		s = replace_once(t, "  flags: [ dlatch ]", "")(s)
		i, j := strings.Index(s, "  fields:\n"), strings.Index(s, "  conds:\n")
		return s[:i] + s[j:]
	})
	expect_fail(t, r, "strict mode needs declared fields or flags")
}

func Test_field_names(t *testing.T) {
	for _, c := range []struct{ old, new, msg string }{
		{"{ name: alu, values: [ add, shr, sub ]", "{ name: 2alu, values: [ add, shr, sub ]", "Field 2alu is not a valid name"},
		{"values: [ add, shr, sub ]", "values: [ add, shr, 9sub ]", "value 9sub is not a valid name"},
		{"  flags: [ dlatch ]", "  flags: [ dlatch, begin ]", "Flag begin is a Verilog keyword"},
		{"  flags: [ dlatch ]", "  flags: [ dlatch, uaddr ]", "Flag uaddr is reserved"},
		{"{ name: alu, values: [ add, shr, sub ]", "{ name: w, values: [ add, shr, sub ]", "Field name w is reserved"},
		{"{ name: alu, values: [ add, shr, sub ]", "{ name: amode, values: [ add, shr, sub ]", "Field name amode is reserved"},
		{"{ name: alu, values: [ add, shr, sub ]", "{ name: da, values: [ add, shr, sub ]", "Field name da is reserved"},
		{"{ name: alu, values: [ add, shr, sub ]", "{ name: cc, values: [ add, shr, sub ]", "Field name cc is reserved"},
		{"{ name: jsr, width: 4 }", "{ name: jsr, values: [ nope ], width: 4 }", "Field jsr: nope is not ret, a dynamic jump or a procedure"},
		{"{ name: if,  width: 2 }", "{ name: if, values: [ foo ], width: 2 }", "Field if: foo is not a condition"},
	} {
		r := run_demo(t, replace_once(t, c.old, c.new))
		expect_fail(t, r, c.msg)
	}
	// declared jsr and if values that are valid targets
	r := run_demo(t, func(s string) string {
		s = replace_once(t, "{ name: jsr, width: 4 }", "{ name: jsr, values: [ ret, src, jpt ], width: 4 }")(s)
		return replace_once(t, "{ name: if,  width: 2 }", "{ name: if, values: [ zero ], width: 2 }")(s)
	})
	if r.err != nil {
		t.Fatalf("%v\n%s", r.err, r.out)
	}
	par := read_out(t, r, "_param.vh")
	if !strings.Contains(par, "ZERO_IF = 2'd1") || !strings.Contains(par, "CC_IF = 2'd2") || !strings.Contains(par, "JPT_JSR = 4'd3") {
		t.Errorf("declared values must come first:\n%s", par)
	}
}

func Test_selector_width(t *testing.T) {
	r := run_demo(t, nil)
	dec := read_out(t, r, "_dec.vh")
	if !strings.Contains(dec, "localparam AMODE_W = 3;") || !strings.Contains(dec, "localparam BMODE_W = 2;") {
		t.Errorf("missing selector widths:\n%s", dec)
	}
}

// Errors from the expansion code return through Make, which removes the
// outputs of extension mode
func Test_error_cleanup(t *testing.T) {
	dir := t.TempDir()
	src, _ := os.ReadFile(filepath.Join("testdata", "demo", "ucode", "demo.yaml"))
	r := run_yaml_in(t, dir, string(src))
	if r.err != nil {
		t.Fatal(r.err)
	}
	// an undefined ${var} in a procedure
	bad := string(src) + "  - name: oops\n    steps: 1\n    seq: [ \"${nothere}\" ]\n"
	r = run_yaml_in(t, dir, bad)
	if r.err == nil || !strings.Contains(r.err.Error(), "Cannot find ucode parameter nothere") {
		t.Errorf("unexpected result: %v", r.err)
	}
	for _, ext := range []string{".uc", ".vh", "_param.vh", "_dec.vh"} {
		if _, e := os.Stat(r.prefix + ext); e == nil {
			t.Errorf("%s left behind after an error", ext)
		}
	}
}

// broken YAML files are returned as errors, not process exits
func Test_broken_yaml_errors(t *testing.T) {
	dir := t.TempDir()
	for text, msg := range map[string]string{
		"config: [": "yaml",
		"config: { entries: 4, entry_len: 4 }\nops: [ { name: A, op: 0, cycles: 1 } ]\nucode: [ { mnemo: [ B ], seq: [ x ] } ]\n":     "Missing OP definition for mnemonic B",
		"config: { entries: 4, entry_len: 4 }\nops: [ { name: A, op: 0, cycles: 1 } ]\nucode: [ { mnemo: [ A ], seq: [ x_y_z ] } ]\n": "Only one _ is allowed",
	} {
		r := run_yaml_in(t, dir, text)
		if r.err == nil || !strings.Contains(r.err.Error(), msg) {
			t.Errorf("%q: expected an error with %q, got %v", text, msg, r.err)
		}
	}
	if e := Make("nosuchmodule", "none.yaml", Options{}); e == nil {
		t.Error("expected an error for a missing file")
	}
}

// Sparse steps and packed layout

func Test_sparse_seq_parse(t *testing.T) {
	var c struct {
		Seq UcSeq `yaml:"seq"`
	}
	ok := []struct {
		src  string
		want []string
	}{
		{`seq: [ a, "", b ]`, []string{"a", "", "b"}},
		{`seq: { 2: a, 0: "b, c" }`, []string{"b, c", "", "a"}},
		{`seq: { len: 4, 1: [ x, z ] }`, []string{"", "x, z", "", ""}},
	}
	for _, each := range ok {
		c.Seq = nil
		if e := yaml.Unmarshal([]byte(each.src), &c); e != nil {
			t.Fatalf("%s: %v", each.src, e)
		}
		if strings.Join(c.Seq, "|") != strings.Join(each.want, "|") {
			t.Errorf("%s gives %q", each.src, c.Seq)
		}
	}
	for _, src := range []string{`seq: { 0: [ "a", yes ] }`, `seq: { len: 2, 3: a }`, `seq: { -1: a }`, `seq: { x: a }`, `seq: { len: 0 }`} {
		if e := yaml.Unmarshal([]byte(src), &c); e == nil {
			t.Errorf("%s must fail", src)
		}
	}
}

func Test_sparse_equals_dense(t *testing.T) {
	dense := `
config:
  entry_len: 32
  entries: 32
  cycle_factor: 4
  bus_error: berr
  strict: true
  fields: [ { name: bus, values: [ fetch, rd ] } ]
  bus: { start: [ fetch_bus, rd_bus ], read: [ fetch_bus, rd_bus ], use: [ ni ], length: 12, capture: 9 }
ops:
  - { name: A, match: "0001 ----", cycles: 6 }
ucode:
  - name: reset
    start: 0
    no_auto: true
    cycles: 3
    seq: [ fetch_bus, "", "", "", "", "", "", "", "", "", "", ni ]
  - { name: berr, start: -1, cycles: 1, seq: [ "", "", "", halt ] }
  - mnemo: [ A ]
    seq: [ rd_bus, "", "", "", "", "", "", "", "", "", "", "", fetch_bus, "", "", "", "", "", "", "", "", "", "", ni ]
`
	sparse := strings.Replace(strings.Replace(dense,
		`seq: [ fetch_bus, "", "", "", "", "", "", "", "", "", "", ni ]`, `seq: { 0: fetch_bus, 11: ni }`, 1),
		`seq: [ rd_bus, "", "", "", "", "", "", "", "", "", "", "", fetch_bus, "", "", "", "", "", "", "", "", "", "", ni ]`,
		`seq: { len: 24, 0: rd_bus, 12: fetch_bus, 23: ni }`, 1)
	if sparse == dense {
		t.Fatal("no change")
	}
	dir := t.TempDir()
	rd := run_yaml_in(t, filepath.Join(dir, "d"), dense)
	rs := run_yaml_in(t, filepath.Join(dir, "s"), sparse)
	if rd.err != nil || rs.err != nil {
		t.Fatalf("%v %v\n%s", rd.err, rs.err, rd.out+rs.out)
	}
	for _, ext := range []string{".uc", "_param.vh", "_dec.vh", "_fields.vh"} {
		if read_out(t, rd, ext) != read_out(t, rs, ext) {
			t.Errorf("%s differs between dense and sparse", ext)
		}
	}
}

func packed(s string) string {
	return strings.Replace(s, "  strict: true\n", "  strict: true\n  layout: packed\n", 1)
}

// parse_addr collects "NAME -> address" from lines that match re
func parse_addr(t *testing.T, text, re string) map[string]int {
	t.Helper()
	m := make(map[string]int)
	for _, each := range regexp.MustCompile(re).FindAllStringSubmatch(text, -1) {
		v, e := strconv.ParseInt(each[2], 16, 32)
		if e != nil {
			t.Fatal(e)
		}
		m[strings.ToUpper(each[1])] = int(v)
	}
	return m
}

func Test_packed_layout(t *testing.T) {
	src, _ := os.ReadFile(filepath.Join("testdata", "demo", "ucode", "demo.yaml"))
	test_list = true
	defer func() { test_list, test_report = false, false }()
	dir := t.TempDir()
	run := func(sub, text string) ext_run {
		e := os.MkdirAll(filepath.Join(dir, sub), 0755)
		if e != nil {
			t.Fatal(e)
		}
		r := run_yaml_in(t, filepath.Join(dir, sub), text)
		if r.err != nil {
			t.Fatalf("%v\n%s", r.err, r.out)
		}
		return r
	}
	rp := run("p", packed(string(src)))
	rl := run("l", string(src))
	uc, dec, par, vh := read_out(t, rp, ".uc"), read_out(t, rp, "_dec.vh"), read_out(t, rp, "_param.vh"), read_out(t, rp, ".vh")
	words := strings.Count(uc, "\n")
	if !strings.Contains(dec, fmt.Sprintf("UCODE_WORDS = %d,", words)) || !strings.Contains(dec, fmt.Sprintf("UCODE_AW = %d,", clog2(words))) {
		t.Errorf("bad size exports for %d words:\n%s", words, dec)
	}
	if words >= 64*32/2 {
		t.Errorf("the packed ROM is not smaller: %d words", words)
	}
	if strings.Contains(dec, "function [5:0] demo_entry(") {
		t.Error("the entry-index function must not exist in packed mode")
	}
	seqa := parse_addr(t, par, `localparam (\w+)_SEQA +=\s*\d+'h([0-9A-F]+);`)
	// decode addresses point at the op starts in the listing
	lst_packed := read_listing(t, rp)
	for _, each := range regexp.MustCompile(`: demo_entry_ua = \d+'h([0-9A-F]+); // (\w+)`).FindAllStringSubmatch(dec, -1) {
		a, _ := strconv.ParseInt(each[1], 16, 32)
		if lst_packed[int(a)] != each[2] {
			t.Errorf("decode of %s points at %X, which holds %q", each[2], a, lst_packed[int(a)])
		}
	}
	if !strings.Contains(dec, fmt.Sprintf("default: demo_entry_ua = %d'h%X;", clog2(words), seqa["BERR"])) {
		t.Errorf("unmatched words must go to berr:\n%s", dec)
	}
	// mode jumps and jsr targets use the procedure addresses
	for _, each := range regexp.MustCompile(`MODE_\w+: (?:src|bsrc)_ua = \d+'h([0-9A-F]+); // (\w+)`).FindAllStringSubmatch(dec, -1) {
		a, _ := strconv.ParseInt(each[1], 16, 32)
		if int(a) != seqa[strings.ToUpper(each[2])] {
			t.Errorf("jump to %s at %X, SEQA %X", each[2], a, seqa[strings.ToUpper(each[2])])
		}
	}
	if !strings.Contains(dec, fmt.Sprintf("default: src_ua = %d'h%X; // error entry", clog2(words), seqa["BERR"])) {
		t.Errorf("NONE must go to berr:\n%s", dec)
	}
	for _, name := range []string{"JPT", "SRLZ"} {
		want := fmt.Sprintf("%s_JSR:", name)
		line := ""
		for l := range strings.SplitSeq(vh, "\n") {
			if strings.Contains(l, want) {
				line = l
			}
		}
		if !strings.Contains(line, fmt.Sprintf("jsr_ua = %d'h%X;", clog2(words), seqa[name])) {
			t.Errorf("bad jsr target for %s: %q", name, line)
		}
	}
	// every packed block holds the same words as its entry in the default layout
	ucl := strings.Split(read_out(t, rl, ".uc"), "\n")
	ucp := strings.Split(uc, "\n")
	lst_entries := read_listing(t, rl)
	starts := sorted_int_keys(lst_packed)
	for k, a := range starts {
		end := words
		if k+1 < len(starts) {
			end = starts[k+1]
		}
		name := lst_packed[a]
		e := -1
		for ea, n := range lst_entries {
			if n == name {
				e = ea
			}
		}
		if name == "berr" { // the first bus_error copy, where unmatched words go
			m := regexp.MustCompile(`default: demo_entry = 6'h([0-9A-F]+);`).FindStringSubmatch(read_out(t, rl, "_dec.vh"))
			v, _ := strconv.ParseInt(m[1], 16, 32)
			e = int(v) * 32
		}
		if e < 0 {
			t.Fatalf("%s not found in the default listing", name)
		}
		for i := 0; i < end-a; i++ {
			if ucp[a+i] != ucl[e+i] {
				t.Errorf("%s step %d differs", name, i)
			}
		}
	}
	// the cycle report does not depend on the layout
	test_report = true
	p2, l2 := run("p2", packed(string(src))), run("l2", string(src))
	if p2.out != l2.out {
		t.Errorf("the reports differ:\n%s\n%s", p2.out, l2.out)
	}
}

func read_listing(t *testing.T, r ext_run) map[int]string {
	t.Helper()
	m := make(map[int]string)
	for l := range strings.SplitSeq(read_out(t, r, ".lst"), "\n") {
		_, after, ok := strings.Cut(l, "; ")
		if !ok {
			continue
		}
		a, e := strconv.ParseInt(strings.Fields(l)[0], 16, 32)
		if e != nil {
			t.Fatal(e)
		}
		m[int(a)] = strings.TrimSpace(after)
	}
	return m
}

func sorted_int_keys(m map[int]string) []int {
	keys := make([]int, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Ints(keys)
	return keys
}

func Test_packed_needs_match(t *testing.T) {
	r := run_demo(t, func(s string) string {
		return replace_once(t, "ops:\n", "ops:\n  - { name: NOP, op: 0x1F, cycles: 3 }\n")(packed(s))
	})
	expect_fail(t, r, "layout packed: OP NOP needs a match pattern")
	r = run_demo(t, replace_once(t, "  strict: true\n", "  strict: true\n  layout: tight\n"))
	expect_fail(t, r, "config.layout must be packed or entries")
}

// Sparse and packed review

func Test_packed_needs_strict(t *testing.T) {
	r := run_demo(t, func(s string) string { return replace_once(t, "  strict: true\n", "  layout: packed\n")(s) })
	expect_fail(t, r, "layout packed needs strict: true")
}

func Test_sparse_duplicate_step(t *testing.T) {
	var c struct {
		Seq UcSeq `yaml:"seq"`
	}
	if e := yaml.Unmarshal([]byte(`seq: { 4: fetch_bus, 4: wr_bus }`), &c); e == nil || !strings.Contains(e.Error(), "step 4 appears twice") {
		t.Errorf("a repeated step must fail: %v", e)
	}
	// YAML errors exit in read_yaml, so this goes through the unmarshaller only
}

func Test_rom_aw(t *testing.T) {
	r := run_demo(t, func(s string) string {
		return replace_once(t, "  strict: true\n", "  strict: true\n  rom_aw: 10\n")(packed(s))
	})
	if r.err != nil {
		t.Fatalf("%v\n%s", r.err, r.out)
	}
	dec, par, vh := read_out(t, r, "_dec.vh"), read_out(t, r, "_param.vh"), read_out(t, r, ".vh")
	if !strings.Contains(dec, "UCODE_AW = 10,") || !strings.Contains(dec, "demo_entry_ua(input [15:0]") || !strings.Contains(dec, "function [9:0] demo_entry_ua") {
		t.Errorf("rom_aw not applied to _dec.vh:\n%s", dec)
	}
	if !strings.Contains(par, "RESET_SEQA           = 10'h0;") {
		t.Errorf("rom_aw not applied to SEQA:\n%s", par)
	}
	if !strings.Contains(vh, "reg [9:0] jsr_ua, jsr_ret, uaddr;") {
		t.Errorf("rom_aw not applied to .vh:\n%s", vh)
	}
	r = run_demo(t, func(s string) string {
		return replace_once(t, "  strict: true\n", "  strict: true\n  rom_aw: 8\n")(packed(s))
	})
	expect_fail(t, r, "more than rom_aw (8 bits) holds")
}

// _cfg.vh and packed defaults

func Test_cfg_vh(t *testing.T) {
	r := run_demo(t, packed)
	if r.err != nil {
		t.Fatalf("%v\n%s", r.err, r.out)
	}
	cfg, dec := read_out(t, r, "_cfg.vh"), read_out(t, r, "_dec.vh")
	words := regexp.MustCompile(`UCODE_WORDS = (\d+)`).FindStringSubmatch(dec)[1]
	aw := regexp.MustCompile(`UCODE_AW = (\d+)`).FindStringSubmatch(dec)[1]
	for _, want := range []string{"`ifndef OUT_CFG_VH", "`define OUT_CFG_VH", "`define OUT_UCODE_AW " + aw + "\n",
		"`define OUT_UCODE_DW 20\n", "`define OUT_UCODE_WORDS " + words + "\n", "`define OUT_JSR_DEPTH 1\n",
		"`define OUT_IR_W 16\n", "`define OUT_NCOND 2\n", "`endif"} {
		if !strings.Contains(cfg, want) {
			t.Errorf("missing %q in _cfg.vh:\n%s", want, cfg)
		}
	}
	for in, want := range map[string]string{"/a/z8002": "Z8002", "65c02": "UC65C02", "x/my-cpu.v1": "MY_CPU_V1"} {
		if got := cfg_prefix(in); got != want {
			t.Errorf("cfg_prefix(%s)=%s, want %s", in, got, want)
		}
	}
	legacy := run_yaml(t, `
config: { entry_len: 4, entries: 2, cycle_factor: 1 }
ops:
  - { name: NOP, op: 0, cycles: 1 }
ucode:
  - mnemo: [ NOP ]
    seq: [ ni ]
`)
	if _, e := os.Stat(legacy.prefix + "_cfg.vh"); e == nil {
		t.Error("legacy YAMLs must not get _cfg.vh")
	}
}

func Test_packed_defaults(t *testing.T) {
	src, _ := os.ReadFile(filepath.Join("testdata", "demo", "ucode", "demo.yaml"))
	full := packed(string(src))
	bare := full
	for _, line := range []string{"  entry_len: 32\n", "  entries: 64\n", "  auto: { min: 32, max: 63 }\n"} {
		if !strings.Contains(bare, line) {
			t.Fatalf("missing %q", line)
		}
		bare = strings.Replace(bare, line, "", 1)
	}
	test_report = true
	defer func() { test_report = false }()
	dir := t.TempDir()
	rf := run_yaml_in(t, filepath.Join(dir, "f"), full)
	rb := run_yaml_in(t, filepath.Join(dir, "b"), bare)
	if rf.err != nil || rb.err != nil {
		t.Fatalf("%v %v\n%s", rf.err, rb.err, rb.out)
	}
	if rf.out != rb.out {
		t.Errorf("the reports differ:\n%s\n%s", rf.out, rb.out)
	}
	w := func(r ext_run) string {
		return regexp.MustCompile(`UCODE_WORDS = \d+`).FindString(read_out(t, r, "_dec.vh"))
	}
	if w(rf) != w(rb) {
		t.Errorf("word counts differ: %s %s", w(rf), w(rb))
	}
	// outside packed mode they are still required
	r := run_yaml(t, strings.Replace(bare, "  layout: packed\n", "", 1))
	expect_fail(t, r, "Set non-zero values for entry_len and entries")
}

// Dictionary ROM

func Test_dict_rom(t *testing.T) {
	src, _ := os.ReadFile(filepath.Join("testdata", "demo", "ucode", "demo.yaml"))
	for _, layout := range []string{"entries", "packed"} {
		plain := strings.Replace(string(src), "  strict: true\n", "  strict: true\n  layout: "+layout+"\n", 1)
		dict := strings.Replace(plain, "  rom: external", "  rom: dict", 1)
		if dict == plain {
			t.Fatal("no change")
		}
		dir := t.TempDir()
		test_list = true
		rp := run_yaml_in(t, filepath.Join(dir, "p"), plain)
		rd := run_yaml_in(t, filepath.Join(dir, "d"), dict)
		test_list = false
		if rp.err != nil || rd.err != nil {
			t.Fatalf("%v %v\n%s", rp.err, rd.err, rd.out)
		}
		words := strings.Fields(read_out(t, rp, ".uc"))
		index := strings.Fields(read_out(t, rd, ".uc"))
		dv, dec, cfg := read_out(t, rd, "_dict.vh"), read_out(t, rd, "_dec.vh"), read_out(t, rd, "_cfg.vh")
		dw := len(words[0])
		entries := make(map[int]string)
		for _, m := range regexp.MustCompile(`(\d+)'d(\d+): out_dict = (\d+)'b([01]+);`).FindAllStringSubmatch(dv, -1) {
			k, _ := strconv.Atoi(m[2])
			entries[k] = m[4]
		}
		ndict := len(entries)
		iw := clog2(ndict)
		if len(index) != len(words) {
			t.Fatalf("%s: %d indices for %d words", layout, len(index), len(words))
		}
		for k := range words {
			if len(index[k]) != iw {
				t.Fatalf("%s: index width %d, want %d", layout, len(index[k]), iw)
			}
			v, _ := strconv.ParseInt(index[k], 2, 32)
			if entries[int(v)] != words[k] {
				t.Fatalf("%s: word %d decodes to %s, want %s", layout, k, entries[int(v)], words[k])
			}
		}
		if entries[0] != strings.Repeat("0", dw) {
			t.Errorf("%s: index 0 must be idle: %s", layout, entries[0])
		}
		for _, want := range []string{fmt.Sprintf("UCODE_NDICT = %d,", ndict), fmt.Sprintf("UCODE_IW = %d;", iw)} {
			if !strings.Contains(dec, want) {
				t.Errorf("%s: missing %q in _dec.vh", layout, want)
			}
		}
		for _, want := range []string{fmt.Sprintf("`define OUT_UCODE_NDICT %d\n", ndict), fmt.Sprintf("`define OUT_UCODE_IW %d\n", iw)} {
			if !strings.Contains(cfg, want) {
				t.Errorf("%s: missing %q in _cfg.vh", layout, want)
			}
		}
		if !strings.Contains(dv, fmt.Sprintf("function [%d:0] out_dict(input [%d:0] dict_idx);", dw-1, iw-1)) {
			t.Errorf("%s: bad function header:\n%s", layout, dv)
		}
		if read_out(t, rp, ".vh") != strings.Replace(read_out(t, rd, ".vh"), filepath.Join(dir, "d"), filepath.Join(dir, "p"), -1) {
			t.Errorf("%s: .vh must not change in dictionary mode", layout)
		}
		if read_out(t, rp, "_fields.vh") != read_out(t, rd, "_fields.vh") {
			t.Errorf("%s: _fields.vh changed", layout)
		}
		if !strings.Contains(rd.out, fmt.Sprintf("ucode dictionary: %d distinct words, %d-bit indices", ndict, iw)) ||
			!strings.Contains(read_out(t, rd, ".lst"), "; ucode dictionary:") {
			t.Errorf("%s: missing dictionary size in the listing output:\n%s", layout, rd.out)
		}
	}
	r := run_demo(t, replace_once(t, "  rom: external", "  rom: lut"))
	expect_fail(t, r, `config.rom can only be "external" or "dict"`)
}
