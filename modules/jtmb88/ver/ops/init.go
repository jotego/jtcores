// SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
// SPDX-License-Identifier: GPL-3.0-or-later

// Generates the programs and the expected results for the jtmb88 per-
// instruction tests. The expected values were worked out by hand from the
// MB8840 series data sheet (Table 5, flag legend on page 1-23). Where the
// data sheet is silent the value follows the behaviour described in
// modules/jtmb88/README.md (MAME as a reference), and the case says so.
//
// Outputs: rom.hex  (1kB per case, case n at n*1024)
//          cases.txt (one line of decimal fields per case, see test.v)
//          names.txt (case index and name)
package main

import (
	"fmt"
	"log"
	"os"
	"strconv"
	"strings"
)

type E map[string]int

type testcase struct {
	name string
	prog string
	exp  E // expected values. Missing fields are not checked
	stim E // k, r, si, irq (mc count when IRQ falls, -1: never), tc (number of TC pulses)
}

var fields = []string{"halt", "cyc", "a", "x", "y", "si", "pio", "st", "zf", "cf", "vf", "sf",
	"o", "p", "r", "th", "tl", "sb", "r1a", "r1v", "r2a", "r2v", "owc", "pwc", "rwc", "rwm", "so"}

// Stimulus. irq, irq2: machine cycle at which IRQ falls (-1: never). irqw: IRQ
// low time in cen pulses (-1: stays low). tc: number of TC pulses, falling at
// cycles 10, 12, 14... and low for tcw cen pulses (-1: one machine cycle).
// sc: number of SC pulses, falling at cycles 10, 16, 22... and rising three
// cycles later.
var stims = []string{"k", "r", "sin", "irq", "irqw", "irq2", "tc", "tcw", "sc"}

var single = map[string]int{
	"NOP": 0x00, "OUTO": 0x01, "OUTP": 0x02, "OUT": 0x03, "TAY": 0x04, "TATH": 0x05, "TATL": 0x06, "TAS": 0x07,
	"ICY": 0x08, "ICM": 0x09, "STIC": 0x0a, "X": 0x0b, "ROL": 0x0c, "L": 0x0d, "ADC": 0x0e, "AND": 0x0f,
	"DAA": 0x10, "DAS": 0x11, "INK": 0x12, "IN": 0x13, "TYA": 0x14, "TTHA": 0x15, "TTLA": 0x16, "TSA": 0x17,
	"DCY": 0x18, "DCM": 0x19, "STDC": 0x1a, "XX": 0x1b, "ROR": 0x1c, "ST": 0x1d, "SBC": 0x1e, "OR": 0x1f,
	"SETR": 0x20, "SETC": 0x21, "RSTR": 0x22, "RSTC": 0x23, "TSTR": 0x24, "TSTI": 0x25, "TSTV": 0x26, "TSTS": 0x27,
	"TSTC": 0x28, "TSTZ": 0x29, "STS": 0x2a, "LS": 0x2b, "RTS": 0x2c, "NEG": 0x2d, "C": 0x2e, "EOR": 0x2f,
	"RTI": 0x3c, "HALT": 0x00,
}

// opcode base, operand range low/high
var withArg = map[string][3]int{
	"SBIT": {0x30, 0, 3}, "RBIT": {0x34, 0, 3}, "TBIT": {0x38, 0, 3},
	"SETD": {0x40, 0, 3}, "RSTD": {0x44, 0, 3}, "TSTD": {0x48, 8, 11}, "TBA": {0x4c, 0, 3},
	"XD": {0x50, 0, 3}, "XYD": {0x54, 4, 7}, "LXI": {0x58, 0, 7},
	"AI": {0x70, 0, 15}, "LYI": {0x80, 0, 15}, "LI": {0x90, 0, 15}, "CYI": {0xa0, 0, 15}, "CI": {0xb0, 0, 15},
}

func num(s string, labels map[string]int, pass int) int {
	if v, ok := labels[s]; ok {
		return v
	}
	v, err := strconv.ParseInt(s, 0, 32)
	if err != nil {
		if pass == 0 {
			return 0
		}
		log.Fatalf("bad operand %q", s)
	}
	return int(v)
}

// assemble returns the 1kB image and the address of HALT
func assemble(prog string) ([]byte, int) {
	labels := map[string]int{}
	var rom []byte
	halt := -1
	for pass := 0; pass < 2; pass++ {
		rom = make([]byte, 1024)
		pc := 0
		for _, st := range strings.FieldsFunc(prog, func(r rune) bool { return r == ';' || r == '\n' }) {
			st = strings.TrimSpace(st)
			if k := strings.Index(st, ":"); k >= 0 {
				labels[strings.TrimSpace(st[:k])] = pc
				st = strings.TrimSpace(st[k+1:])
			}
			if st == "" {
				continue
			}
			f := strings.Fields(st)
			mn := strings.ToUpper(f[0])
			arg := 0
			if len(f) > 1 {
				arg = num(f[1], labels, pass)
			}
			emit := func(b ...int) {
				for _, v := range b {
					rom[pc] = byte(v)
					pc++
				}
			}
			switch {
			case mn == "ORG":
				pc = arg
			case mn == "HALT":
				halt = pc
				emit(0)
			case single[mn] != 0 || mn == "NOP":
				emit(single[mn])
			case withArg[mn] != [3]int{}:
				d := withArg[mn]
				if arg < d[1] || arg > d[2] {
					log.Fatalf("operand out of range in %q", st)
				}
				emit(d[0] + arg - d[1])
			case mn == "JMP":
				emit(0xc0 | (arg & 0x3f))
			case mn == "JPA":
				emit(0x3d, arg&0x1f)
			case mn == "EN":
				emit(0x3e, arg)
			case mn == "DIS":
				emit(0x3f, arg)
			case mn == "CALL":
				emit(0x60|(arg>>8), arg&0xff)
			case mn == "JPL":
				emit(0x68|(arg>>8), arg&0xff)
			default:
				log.Fatalf("unknown instruction %q", st)
			}
		}
	}
	if halt < 0 {
		log.Fatalf("missing HALT in %q", prog)
	}
	return rom, halt
}

func nops(n int) string { return strings.Repeat("NOP;", n) }

var cases = []testcase{
	// constant transfer
	{"li_lyi_lxi", "LI 5; LYI 10; LXI 7; HALT", E{"a": 5, "y": 10, "x": 7, "zf": 0, "st": 1, "cf": 0, "cyc": 3}, nil},
	{"li_zero", "LI 0; HALT", E{"a": 0, "zf": 1, "st": 1, "cyc": 1}, nil},
	{"lxi_zero", "LI 3; LXI 0; HALT", E{"x": 0, "zf": 1, "a": 3, "cyc": 2}, nil},
	// register to register
	{"tay_tya", "LI 9; TAY; LI 0; TYA; HALT", E{"a": 9, "y": 9, "zf": 0, "st": 1, "cyc": 4}, nil},
	{"tya_zero", "LYI 0; LI 5; TYA; HALT", E{"a": 0, "zf": 1, "cyc": 3}, nil},
	{"xx", "LI 6; LXI 3; XX; HALT", E{"a": 3, "x": 6, "zf": 0, "cyc": 3}, nil},
	{"xx_zero", "LI 6; LXI 0; XX; HALT", E{"a": 0, "x": 6, "zf": 1, "cyc": 3}, nil},
	{"tas_tsa", "LI 11; TAS; LI 0; TSA; HALT", E{"a": 11, "sb": 11, "zf": 0, "cyc": 4}, nil},
	// register to memory
	{"st_l", "LXI 2; LYI 5; LI 12; ST; LI 0; L; HALT", E{"a": 12, "zf": 0, "st": 1, "r1a": 0x25, "r1v": 12, "cyc": 6}, nil},
	{"x_mem", "LXI 1; LYI 3; LI 7; ST; LI 2; X; HALT", E{"a": 7, "r1a": 0x13, "r1v": 2, "zf": 0, "cyc": 6}, nil},
	{"x_zero", "LXI 1; LYI 3; LI 9; X; HALT", E{"a": 0, "zf": 1, "r1a": 0x13, "r1v": 9, "cyc": 4}, nil},
	{"stic_carry", "LYI 15; LI 4; STIC; HALT", E{"y": 0, "st": 0, "zf": 1, "cf": 0, "r1a": 0x0f, "r1v": 4, "cyc": 3}, nil},
	{"stic", "LYI 3; LI 1; STIC; HALT", E{"y": 4, "st": 1, "zf": 0, "r1a": 3, "r1v": 1, "cyc": 3}, nil},
	{"stdc_borrow", "LYI 0; LI 8; STDC; HALT", E{"y": 15, "st": 0, "zf": 0, "r1a": 0, "r1v": 8, "cyc": 3}, nil},
	{"stdc_zero", "LYI 1; LI 2; STDC; HALT", E{"y": 0, "st": 1, "zf": 1, "r1a": 1, "r1v": 2, "cyc": 3}, nil},
	{"sts_ls", "LI 11; TAS; LXI 1; LYI 1; STS; LYI 2; LI 6; ST; LS; TSA; HALT",
		E{"a": 6, "sb": 6, "x": 1, "y": 2, "zf": 0, "r1a": 0x11, "r1v": 11, "r2a": 0x12, "r2v": 6, "cyc": 10}, nil},
	{"sts_zero", "LI 5; ST; LI 0; TAS; LI 5; STS; HALT", E{"zf": 1, "r1a": 0, "r1v": 0, "cyc": 6}, nil},
	{"ls_zero", "LI 7; TAS; LI 3; LS; HALT", E{"sb": 0, "zf": 1, "a": 3, "cyc": 4}, nil},
	{"xd", "LXI 3; LYI 3; LI 9; XD 2; LI 4; XD 2; HALT", E{"a": 9, "r1a": 2, "r1v": 4, "r2a": 0x33, "r2v": 0, "x": 3, "y": 3, "zf": 0, "cyc": 6}, nil},
	{"xd_zero", "LI 9; XD 1; HALT", E{"a": 0, "zf": 1, "r1a": 1, "r1v": 9, "cyc": 2}, nil},
	{"xyd", "LXI 2; LYI 7; XYD 5; LYI 12; XYD 5; HALT", E{"y": 7, "r1a": 5, "r1v": 12, "zf": 0, "x": 2, "cyc": 5}, nil},
	{"xyd_zero", "LYI 7; XYD 6; HALT", E{"y": 0, "zf": 1, "r1a": 6, "r1v": 7, "cyc": 2}, nil},
	// increment and decrement
	{"icy_carry", "LYI 15; ICY; HALT", E{"y": 0, "st": 0, "zf": 1, "cyc": 2}, nil},
	{"icy", "LYI 7; ICY; HALT", E{"y": 8, "st": 1, "zf": 0, "cyc": 2}, nil},
	{"dcy_borrow", "LYI 0; LI 5; DCY; HALT", E{"y": 15, "st": 0, "zf": 0, "cyc": 3}, nil},
	{"dcy_keeps_zf0", "LYI 1; LI 5; DCY; HALT", E{"y": 0, "st": 1, "zf": 0, "cyc": 3}, nil},
	{"dcy_keeps_zf1", "LYI 3; LI 0; DCY; HALT", E{"y": 2, "st": 1, "zf": 1, "cyc": 3}, nil},
	{"icm_carry", "LXI 3; LYI 2; LI 15; ST; ICM; HALT", E{"r1a": 0x32, "r1v": 0, "st": 0, "zf": 1, "a": 15, "cyc": 5}, nil},
	{"icm", "LYI 2; ICM; HALT", E{"r1a": 2, "r1v": 1, "st": 1, "zf": 0, "cyc": 2}, nil},
	{"dcm_borrow", "LYI 2; DCM; HALT", E{"r1a": 2, "r1v": 15, "st": 0, "zf": 0, "cyc": 2}, nil},
	{"dcm_zero", "LYI 2; LI 1; ST; DCM; HALT", E{"r1a": 2, "r1v": 0, "st": 1, "zf": 1, "cyc": 4}, nil},
	// arithmetic
	{"adc_carry", "LI 9; ST; LI 8; SETC; ADC; HALT", E{"a": 2, "cf": 1, "st": 0, "zf": 0, "cyc": 5}, nil},
	{"adc_zero", "LI 8; ST; ADC; HALT", E{"a": 0, "cf": 1, "st": 0, "zf": 1, "cyc": 3}, nil},
	{"adc", "LI 3; ST; LI 4; SETC; ADC; HALT", E{"a": 8, "cf": 0, "st": 1, "zf": 0, "cyc": 5}, nil},
	// CF=1 on a borrow (SBC, C, CI, CYI): the data sheet only says "affected"; MAME
	{"sbc_borrow", "LI 3; ST; LI 5; SETC; SBC; HALT", E{"a": 13, "cf": 1, "st": 0, "zf": 0, "cyc": 5}, nil},
	{"sbc", "LI 7; ST; LI 2; SBC; HALT", E{"a": 5, "cf": 0, "st": 1, "zf": 0, "cyc": 4}, nil},
	{"sbc_zero", "LI 4; ST; LI 3; SETC; SBC; HALT", E{"a": 0, "cf": 0, "st": 1, "zf": 1, "cyc": 5}, nil},
	{"ai_carry", "LI 14; AI 3; HALT", E{"a": 1, "cf": 1, "st": 0, "zf": 0, "cyc": 2}, nil},
	{"ica_zero", "LI 15; AI 1; HALT", E{"a": 0, "cf": 1, "st": 0, "zf": 1, "cyc": 2}, nil},
	{"ai", "SETC; LI 2; AI 3; HALT", E{"a": 5, "cf": 0, "st": 1, "zf": 0, "cyc": 3}, nil},
	{"dca", "LI 5; AI 15; HALT", E{"a": 4, "cf": 1, "st": 0, "zf": 0, "cyc": 2}, nil},
	{"daa_adj", "LI 12; LYI 0; DAA; HALT", E{"a": 2, "cf": 1, "st": 0, "zf": 1, "cyc": 3}, nil},
	// CF after DAA/DAS when no carry leaves bit 3: MAME (cleared)
	{"daa_cf", "LI 5; SETC; DAA; HALT", E{"a": 11, "cf": 0, "st": 1, "zf": 0, "cyc": 3}, nil},
	{"daa_none", "LI 5; DAA; HALT", E{"a": 5, "cf": 0, "st": 1, "cyc": 2}, nil},
	{"das_adj", "LI 11; DAS; HALT", E{"a": 5, "cf": 1, "st": 0, "cyc": 2}, nil},
	{"das_cf", "LI 3; SETC; DAS; HALT", E{"a": 13, "cf": 0, "st": 1, "cyc": 3}, nil},
	{"neg", "LI 3; LYI 0; NEG; HALT", E{"a": 13, "st": 1, "zf": 1, "cyc": 3}, nil},
	{"neg_zero", "LI 0; LYI 1; NEG; HALT", E{"a": 0, "st": 0, "zf": 0, "cyc": 3}, nil},
	// logic and rotation
	{"and", "SETC; LI 12; ST; LI 10; AND; HALT", E{"a": 8, "zf": 0, "st": 1, "cf": 1, "cyc": 5}, nil},
	{"and_zero", "LI 12; ST; LI 3; AND; HALT", E{"a": 0, "zf": 1, "st": 0, "cyc": 4}, nil},
	{"or", "SETC; LI 12; ST; LI 3; OR; HALT", E{"a": 15, "zf": 0, "st": 1, "cf": 1, "cyc": 5}, nil},
	{"or_zero", "LI 0; OR; HALT", E{"a": 0, "zf": 1, "st": 0, "cyc": 2}, nil},
	{"eor", "SETC; LI 12; ST; LI 10; EOR; HALT", E{"a": 6, "zf": 0, "st": 1, "cf": 1, "cyc": 5}, nil},
	{"eor_zero", "LI 12; ST; EOR; HALT", E{"a": 0, "zf": 1, "st": 0, "cyc": 3}, nil},
	{"rol", "LI 9; SETC; ROL; HALT", E{"a": 3, "cf": 1, "st": 0, "zf": 0, "cyc": 3}, nil},
	{"rol_zero", "LI 8; ROL; HALT", E{"a": 0, "cf": 1, "st": 0, "zf": 1, "cyc": 2}, nil},
	{"rol_nc", "SETC; LI 4; RSTC; ROL; HALT", E{"a": 8, "cf": 0, "st": 1, "zf": 0, "cyc": 4}, nil},
	{"ror", "LI 9; ROR; HALT", E{"a": 4, "cf": 1, "st": 0, "zf": 0, "cyc": 2}, nil},
	{"ror_zero", "LI 1; ROR; HALT", E{"a": 0, "cf": 1, "st": 0, "zf": 1, "cyc": 2}, nil},
	{"ror_cf", "LI 2; SETC; ROR; HALT", E{"a": 9, "cf": 0, "st": 1, "zf": 0, "cyc": 3}, nil},
	// compare
	{"c_gt", "LI 5; ST; LI 3; C; HALT", E{"a": 3, "cf": 0, "zf": 0, "st": 1, "cyc": 4}, nil},
	{"c_lt", "LI 3; ST; LI 5; C; HALT", E{"a": 5, "cf": 1, "zf": 0, "st": 1, "cyc": 4}, nil},
	{"c_eq", "SETC; LI 7; ST; C; HALT", E{"a": 7, "cf": 0, "zf": 1, "st": 0, "cyc": 4}, nil},
	{"ci_eq", "LI 4; CI 4; HALT", E{"a": 4, "cf": 0, "zf": 1, "st": 0, "cyc": 2}, nil},
	{"ci_lt", "LI 5; CI 4; HALT", E{"a": 5, "cf": 1, "zf": 0, "st": 1, "cyc": 2}, nil},
	{"cyi_gt", "LYI 2; CYI 9; HALT", E{"y": 2, "cf": 0, "zf": 0, "st": 1, "cyc": 2}, nil},
	{"cyi_lt", "LYI 9; CYI 2; HALT", E{"cf": 1, "zf": 0, "st": 1, "cyc": 2}, nil},
	{"cyi_eq", "LYI 6; CYI 6; HALT", E{"cf": 0, "zf": 1, "st": 0, "cyc": 2}, nil},
	// bit manipulation and tests
	{"sbit_rbit", "LXI 1; LYI 4; SBIT 2; SBIT 0; SBIT 3; RBIT 2; HALT", E{"r1a": 0x14, "r1v": 9, "cyc": 6}, nil},
	{"tbit_set", "LYI 4; SBIT 1; TBIT 1; HALT", E{"st": 0, "cyc": 3}, nil},
	{"tbit_clr", "LYI 4; SBIT 1; TBIT 2; HALT", E{"st": 1, "cyc": 3}, nil},
	{"tba_set", "LI 5; TBA 2; HALT", E{"st": 0, "cyc": 2}, nil},
	{"tba_clr", "LI 5; TBA 1; HALT", E{"st": 1, "cyc": 2}, nil},
	{"tstc_set", "SETC; TSTC; HALT", E{"st": 0, "cf": 1, "cyc": 2}, nil},
	{"tstc_clr", "RSTC; TSTC; HALT", E{"st": 1, "cf": 0, "cyc": 2}, nil},
	{"tstz_set", "LI 0; TSTZ; HALT", E{"st": 0, "cyc": 2}, nil},
	{"tstz_clr", "LI 1; TSTZ; HALT", E{"st": 1, "cyc": 2}, nil},
	// ST marked "." (not affected) in Table 5 is set again: needed for JMP to be unconditional
	{"st_set_by_nop", "LI 0; CI 0; NOP; HALT", E{"st": 1, "cyc": 3}, nil},
	// branches
	{"jmp", "LI 5; CI 5; JMP bad; LI 7; JMP good; bad: LI 14; good: HALT", E{"a": 7, "cyc": 5}, nil},
	// JMP uses the page of the incremented PC: MAME
	{"jmp_page", "JPL 0x3e; ORG 0x3e; NOP; JMP 5; ORG 0x45; HALT", E{"cyc": 4}, nil},
	{"call_rts", "CALL sub; HALT; ORG 0x123; sub: LI 6; RTS", E{"a": 6, "si": 0, "cyc": 4}, nil},
	{"call_push", "CALL 0x123; ORG 0x123; HALT", E{"si": 1, "cyc": 2}, nil},
	{"call_skip", "LI 5; CI 5; CALL sub; HALT; ORG 0x123; sub: LI 14; RTS", E{"a": 5, "si": 0, "cyc": 4}, nil},
	{"jpl", "JPL far; LI 14; ORG 0x2c0; far: HALT", E{"cyc": 2}, nil},
	{"jpl_skip", "LI 5; CI 5; JPL far; HALT; ORG 0x200; far: LI 14; JMP far", E{"a": 5, "cyc": 4}, nil},
	{"jpa", "LI 3; JPA 5; ORG 0x14c; HALT", E{"a": 3, "cyc": 3}, nil},
	{"jpa_st0", "LI 3; CI 3; JPA 5; ORG 0x14c; HALT", E{"a": 3, "cyc": 4}, nil},
	{"stack_wrap", "CALL 0x100; ORG 0x100; CALL 0x110; ORG 0x110; CALL 0x120; ORG 0x120; CALL 0x130; ORG 0x130; CALL 0x140; ORG 0x140; HALT",
		E{"si": 1, "cyc": 10}, nil},
	// I/O
	{"reset_levels", "HALT", E{"o": 0xff, "p": 15, "r": 0xffff, "pio": 0, "a": 0, "x": 0, "y": 0, "st": 1, "zf": 0, "cf": 0, "cyc": 0}, nil},
	{"ink", "INK; HALT", E{"a": 10, "zf": 0, "cyc": 1}, E{"k": 10}},
	{"ink_zero", "LI 5; INK; HALT", E{"a": 0, "zf": 1, "cyc": 2}, E{"k": 0}},
	{"in", "LYI 2; IN; HALT", E{"a": 3, "zf": 0, "cyc": 2}, E{"r": 0x4321}},
	{"out", "LI 5; LYI 1; OUT; HALT", E{"r": 0xff5f, "cyc": 3}, nil},
	{"outp", "LI 9; OUTP; HALT", E{"p": 9, "cyc": 2}, nil},
	{"outo", "LI 3; RSTC; OUTO; LI 12; SETC; OUTO; HALT", E{"o": 0xc3, "cyc": 6}, nil},
	// SETR/RSTR change the output latch, independently of the pin levels
	{"setr_rstr", "LYI 13; RSTR; LYI 2; RSTR; LYI 0; RSTR; SETR; HALT", E{"r": 0xdffb, "cyc": 7}, E{"r": 0}},
	{"setd_rstd", "RSTD 1; RSTD 3; SETD 1; HALT", E{"r": 0xfff7, "cyc": 3}, E{"r": 0}},
	{"tstd_set", "TSTD 8; HALT", E{"st": 0, "cyc": 1}, E{"r": 0x0100}},
	{"tstd_clr", "TSTD 9; HALT", E{"st": 1, "cyc": 1}, E{"r": 0x0100}},
	{"tstr_set", "LYI 8; TSTR; HALT", E{"st": 0, "cyc": 2}, E{"r": 0x0100}},
	{"tstr_clr", "LYI 7; TSTR; HALT", E{"st": 1, "cyc": 2}, E{"r": 0x0100}},
	// control
	{"en_dis", "EN 0x81; DIS 0x01; HALT", E{"pio": 0x80, "cyc": 4}, nil},
	{"tsti_low", "NOP; TSTI; HALT", E{"st": 0, "cyc": 2}, E{"irq": 0}},
	{"tsti_high", "TSTI; HALT", E{"st": 1, "cyc": 1}, nil},
	// interrupts. The vectors (2, 4, 6) and the 3-cycle entry are not in the data sheet
	{"ext_irq", "JMP main; ORG 2; HALT; ORG 0x10; main: EN 4; spin: JMP spin", E{"halt": 2, "si": 1, "cyc": 25}, E{"irq": 20}},
	{"ext_irq_rti", "JMP main; ORG 2; LXI 0; LYI 0; LI 1; ST; LI 0; SETC; RTI; ORG 0x10; main: EN 4; LI 5; RSTC; LI 0; ST; poll: L; TBA 0; JMP poll; HALT",
		E{"a": 1, "cf": 0, "zf": 0, "st": 1, "si": 0, "cyc": 35}, E{"irq": 20}},
	{"ext_irq_disabled", "JMP main; ORG 2; LI 14; RTI; ORG 0x10; main: " + nops(8) + "EN 4;" + nops(6) + "HALT",
		E{"a": 0, "si": 0, "pio": 4, "cyc": 17}, E{"irq": 3}},
	{"timer_ext", "EN 0x40;" + nops(24) + "TTLA; HALT", E{"a": 5, "th": 0, "tl": 5, "cyc": 27}, E{"tc": 5}},
	{"timer_ovf_vf", "LI 15; TATH; LI 14; TATL; EN 0x40;" + nops(12) + "TSTV; HALT", E{"st": 0, "vf": 0, "th": 0, "tl": 0, "cyc": 19}, E{"tc": 2}},
	{"timer_irq", "JMP main; ORG 4; HALT; ORG 0x10; main: LI 15; TATH; TATL; EN 0x42; spin: JMP spin",
		E{"halt": 4, "si": 1, "th": 0, "tl": 0, "vf": 1, "cyc": 15}, E{"tc": 1}},
	{"timer_int", "JMP main; ORG 4; HALT; ORG 0x10; main: LI 15; TATH; TATL; EN 0x82; spin: JMP spin",
		E{"halt": 4, "si": 1, "th": 0, "tl": 0, "vf": 1, "cyc": 41}, nil},
	{"serial_int", "JMP main; ORG 6; HALT; ORG 0x10; main: EN 0x21; spin: JMP spin",
		E{"halt": 6, "si": 1, "sb": 15, "sf": 1, "cyc": 10}, E{"sin": 1}},
	{"serial_tsts", "LI 0; TAS; EN 0x20;" + nops(6) + "TSA; TSTS; HALT", E{"a": 15, "sb": 15, "st": 0, "sf": 0, "cyc": 12}, E{"sin": 1}},
	{"serial_hold", "EN 0x20;" + nops(8) + "LI 9; TAS;" + nops(3) + "TSA; HALT", E{"a": 9, "sb": 9, "sf": 1, "cyc": 16}, E{"sin": 0}},
	// external shift clock: shifts on the falling SC edge. TSA runs after the 4th
	// falling edge (cycle 28) and before the 4th rising edge (cycle 31)
	{"serial_ext", "LI 0; TAS; EN 0x10;" + nops(26) + "TSA; TSTS; HALT", E{"a": 15, "sb": 15, "st": 0, "sf": 0, "cyc": 32}, E{"sin": 1, "sc": 4}},
	// IRQ and TC pulses of one oscillator clock
	{"irq_short", "JMP main; ORG 2; HALT; ORG 0x10; main: EN 4; spin: JMP spin", E{"halt": 2, "si": 1, "cyc": 25}, E{"irq": 20, "irqw": 1}},
	{"tc_short", "JMP main; ORG 4; HALT; ORG 0x10; main: LI 15; TATH; TATL; EN 0x42; spin: JMP spin",
		E{"halt": 4, "si": 1, "th": 0, "tl": 0, "vf": 1, "cyc": 15}, E{"tc": 1, "tcw": 1}},
	// a second IRQ edge inside the handler waits for RTI and is served at once.
	// M1 marks the handler as busy; a nested entry would set M2
	{"irq_no_nest", "JMP main; ORG 2; JPL h; ORG 0x10; main: EN 4; poll: LXI 0; LYI 0; L; CI 2; JMP poll; HALT;" +
		"ORG 0x20; h: LXI 0; LYI 1; L; CI 0; JPL bad; back: LI 1; ST;" + nops(8) + "LI 0; ST; LYI 0; ICM; RTI;" +
		"bad: LYI 2; LI 1; ST; LYI 1; JPL back",
		E{"a": 2, "si": 0, "r1a": 0, "r1v": 2, "r2a": 2, "r2v": 0, "cyc": 80}, E{"irq": 20, "irqw": 1, "irq2": 36}},
	// external and timer requests in the same cycle: the external one wins
	{"irq_priority", "JMP main; ORG 2; HALT; ORG 4; LI 14; RTI; ORG 0x10; main: LI 15; TATH; TATL; EN 0x46; spin: JMP spin",
		E{"halt": 2, "si": 1, "vf": 1, "cyc": 15}, E{"irq": 10, "tc": 1}},
	// taking an interrupt clears the other pending request
	{"irq_clears_pending", "JMP main; ORG 2; RTI; ORG 4; LI 14; RTI; ORG 0x10; main: LI 15; TATH; TATL; EN 0x46;" + nops(12) + "HALT",
		E{"a": 15, "si": 0, "vf": 1, "cyc": 22}, E{"irq": 10, "irqw": 1, "tc": 1}},
	// port strobes and SO
	{"strobes", "LI 5; LYI 1; OUT; LYI 2; OUT; OUTP; OUTO; SETD 0; LYI 13; RSTR; LI 5; TAS; HALT",
		E{"owc": 1, "pwc": 1, "rwc": 4, "rwm": 15, "so": 1, "o": 0xf5, "p": 5, "r": 0xd55f, "cyc": 12}, nil},
	{"so_low", "LI 4; TAS; HALT", E{"so": 0, "owc": 0, "pwc": 0, "rwc": 0, "cyc": 2}, nil},
	// DAA/DAS limits: adjust only above 9. ZF is not affected
	{"daa_9", "LI 9; DAA; HALT", E{"a": 9, "cf": 0, "st": 1, "zf": 0, "cyc": 2}, nil},
	{"daa_10", "LI 10; DAA; HALT", E{"a": 0, "cf": 1, "st": 0, "zf": 0, "cyc": 2}, nil},
	{"das_9", "LI 9; DAS; HALT", E{"a": 9, "cf": 0, "st": 1, "zf": 0, "cyc": 2}, nil},
	{"das_10", "LI 10; DAS; HALT", E{"a": 4, "cf": 1, "st": 0, "zf": 0, "cyc": 2}, nil},
}

func main() {
	rom, err := os.Create("rom.hex")
	if err != nil {
		log.Fatal(err)
	}
	defer rom.Close()
	exp, _ := os.Create("cases.txt")
	defer exp.Close()
	names, _ := os.Create("names.txt")
	defer names.Close()
	for i, c := range cases {
		img, halt := assemble(c.prog)
		for _, b := range img {
			fmt.Fprintf(rom, "%02x\n", b)
		}
		line := []string{}
		for _, f := range fields {
			v, ok := c.exp[f]
			if f == "halt" {
				if ok && v != halt {
					log.Fatalf("case %s: HALT is at %X", c.name, halt)
				}
				v, ok = halt, true
			}
			if !ok {
				v = -1
			}
			line = append(line, strconv.Itoa(v))
		}
		def := E{"k": 0, "r": 0xffff, "sin": 1, "irq": -1, "irqw": -1, "irq2": -1, "tc": 0, "tcw": -1, "sc": 0}
		for _, s := range stims {
			v, ok := c.stim[s]
			if !ok {
				v = def[s]
			}
			line = append(line, strconv.Itoa(v))
		}
		fmt.Fprintln(exp, strings.Join(line, " "))
		fmt.Fprintf(names, "%d %s\n", i, c.name)
	}
	fmt.Printf("%d cases\n", len(cases))
}
