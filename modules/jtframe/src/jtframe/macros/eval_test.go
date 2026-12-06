/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package macros

import "testing"

func Test_eval(t *testing.T) {
	MakeFromMap(map[string]string{
		"BAR":     "16",
		"BAZ":     "4",
		"GLOBAL":  "0x20",
		"FOO":     "23'h100",
		"SHIFT":   "(FOO>>1)",
		"COMBO":   "3<<8 | BAZ",
		"GLOBAL2": "`GLOBAL+4",
	})
	cases := map[string]int64{
		"0x10":            0x10,
		"23'h2_00000":     0x200000,
		"FOO+22'h20":      0x120,
		"(FOO>>1)+BAR":    0x90,
		"3<<8 | BAZ":      0x304,
		"SHIFT+GLOBAL2":   0x80 + 0x24,
		"`GLOBAL + COMBO": 0x20 + 0x304,
		"-4 + 10":         6,
		"0x2_8000":        0x28000,
		"1_000+BAR":       1016,
	}
	for expr, expected := range cases {
		got, err := Eval(expr)
		if err != nil {
			t.Fatalf("Eval(%q) failed: %v", expr, err)
		}
		if got != expected {
			t.Fatalf("Eval(%q)=%d, wanted %d", expr, got, expected)
		}
	}
}

func Test_eval_rejects_bad_input(t *testing.T) {
	MakeFromMap(map[string]string{
		"A":      "B",
		"B":      "A",
		"BADHEX": "8'hx1",
	})
	cases := []string{
		"",
		"UNKNOWN",
		"(1+2",
		"BADHEX",
		"A",
	}
	for _, expr := range cases {
		if _, err := Eval(expr); err == nil {
			t.Fatalf("Eval(%q) should have failed", expr)
		}
	}
}

func Test_eval_with_symbols(t *testing.T) {
	MakeFromMap(map[string]string{
		"BA2_START": "0x2_8000",
		"SCR_START": "0x2_C000",
		"OBJ":       "0x1800",
		"SHARED":    "1",
	})
	symbols := map[string]string{
		"SCR_OFFSET": "(`SCR_START - `BA2_START)>>1",
		"SCR_NEXT":   "SCR_OFFSET+16",
		"OBJ":        "", // empty: the macro of the same name
		"SHARED":     "2",
	}
	cases := map[string]int64{
		"SCR_OFFSET": 0x2000,
		"SCR_NEXT":   0x2010,
		"OBJ":        0x1800,
		"SHARED":     2,
		"`SHARED":    1,
	}
	for expr, expected := range cases {
		got, err := EvalWith(expr, symbols)
		if err != nil {
			t.Fatalf("EvalWith(%q) failed: %v", expr, err)
		}
		if got != expected {
			t.Fatalf("EvalWith(%q)=%d, wanted %d", expr, got, expected)
		}
	}
	if _, err := Eval("SCR_OFFSET"); err == nil {
		t.Fatalf("symbols leaked into the macro table")
	}
	if _, err := EvalWith("LOOP", map[string]string{"LOOP": "LOOP+1"}); err == nil {
		t.Fatalf("cyclic symbol not detected")
	}
}
