/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package sdram

import (
	"testing"

	"jotego/jtframe/macros"
	"jotego/jtframe/mem"
)

func TestExpressionResolverEvaluatesParamsAndMacros(t *testing.T) {
	macros.MakeFromMap(map[string]string{
		"JTFRAME_BA2_START": "0x200000",
		"SCR_START":         "0x280000",
		"JTFRAME_HEADER":    "0x100",
	})
	params := []mem.Param{
		{Name: "SCR_OFFSET", Value: "(`SCR_START-`JTFRAME_BA2_START)>>1"},
		{Name: "SCR_NEXT", Value: "SCR_OFFSET+16"},
		{Name: "CONST_HEX", Value: "'h30000"},
	}
	symbols := mem.ParamSymbols(params)
	got, err := eval_offset("SCR_NEXT+`JTFRAME_HEADER", symbols)
	if err != nil {
		t.Fatalf("eval returned error: %v", err)
	}
	if got != (0x40000 + 16 + 0x100) {
		t.Fatalf("eval mismatch: got=%X", got)
	}
	got, err = eval_offset("CONST_HEX", symbols)
	if err != nil {
		t.Fatalf("eval const returned error: %v", err)
	}
	if got != 0x30000 {
		t.Fatalf("const mismatch: got=%X want=%X", got, 0x30000)
	}
}

func TestExpressionResolverUsesMacroForEmptyParamValue(t *testing.T) {
	macros.MakeFromMap(map[string]string{
		"OBJ_OFFSET": "0x1800",
	})
	params := []mem.Param{
		{Name: "OBJ_OFFSET", Value: ""},
	}
	got, err := eval_offset("OBJ_OFFSET", mem.ParamSymbols(params))
	if err != nil {
		t.Fatalf("eval returned error: %v", err)
	}
	if got != 0x1800 {
		t.Fatalf("eval mismatch: got=%X want=%X", got, 0x1800)
	}
}
