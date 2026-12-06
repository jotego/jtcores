/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mem

import (
	"os"
	"testing"

	"jotego/jtframe/macros"
)

// sarms macros use Verilog-style underscores, as in 0x2_8000
func TestSarmsParamOffsets(t *testing.T) {
	if _, e := os.Stat(os.Getenv("CORES") + "/sarms/cfg/mem.yaml"); e != nil {
		t.Skip("sarms core not available")
	}
	restore := macros.Backup()
	defer restore()
	macros.MakeMacros("sarms", "mister")
	var cfg MemConfig
	if e := ParseFile("sarms", "mem.yaml", &cfg); e != nil {
		t.Fatal(e)
	}
	symbols := ParamSymbols(cfg.Params)
	expected := map[string]int64{"STAR_OFFSET": 16384, "SCR_OFFSET": 8192, "MAP_OFFSET": 131072}
	for name, want := range expected {
		got, e := macros.EvalWith(name, symbols)
		if e != nil {
			t.Fatalf("%s: %v", name, e)
		}
		if got != want {
			t.Errorf("%s=%d, wanted %d", name, got, want)
		}
	}
}
