/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import (
	"os"
	"path/filepath"
	"testing"

	"jotego/jtframe/mem"
)

// make_mem_test_core writes a minimal core under a temporary JTROOT and
// moves to a temporary folder, as mem --local writes there
func make_mem_test_core(t *testing.T, memyaml string) string {
	root := t.TempDir()
	cfg := filepath.Join(root, "cores", "memtest", "cfg")
	if e := os.MkdirAll(cfg, 0755); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(filepath.Join(cfg, "macros.def"), []byte("CORENAME=MEMTEST\nJTFRAME_WIDTH=320\nJTFRAME_HEIGHT=240\n"), 0644); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(filepath.Join(cfg, "mem.yaml"), []byte(memyaml), 0644); e != nil {
		t.Fatal(e)
	}
	t.Setenv("JTROOT", root)
	t.Setenv("CORES", filepath.Join(root, "cores"))
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	t.Chdir(t.TempDir())
	return "memtest"
}

const mem_test_yaml = `
sdram:
  banks:
    - buses: [ { name: main, addr_width: 16, data_width: 8 } ]
`

func Test_mem_verbose(t *testing.T) {
	core := make_mem_test_core(t, mem_test_yaml)
	old_args, old_verbose := mem_args, verbose
	defer func() { mem_args, verbose = old_args, old_verbose }()
	mem_args = mem.Args{Target: "mist", Local: true}
	verbose = true
	run_mem_cmd(nil, []string{core})
	if !mem_args.Verbose {
		t.Error("jtframe mem -v did not reach the mem package")
	}
}
