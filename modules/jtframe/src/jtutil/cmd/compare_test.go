/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func small_test_file(t *testing.T, name string, data []byte) string {
	if e := os.MkdirAll(filepath.Dir(name), 0755); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(name, data, 0644); e != nil {
		t.Fatal(e)
	}
	return name
}

func TestCompare_returns_match_errors(t *testing.T) {
	dir := t.TempDir()
	header := "$scope module TOP $end\n$var wire 1 ! %s $end\n$upscope $end\n$enddefinitions $end\n#0\n$dumpvars\n0!\n$end\n"
	a := small_test_file(t, filepath.Join(dir, "a.vcd"), []byte(strings.Replace(header, "%s", "x", 1)))
	b := small_test_file(t, filepath.Join(dir, "b.vcd"), []byte(strings.Replace(header, "%s", "y", 1)))
	if e := compareCmd.RunE(compareCmd, []string{a, b}); e == nil {
		t.Fatal("unmatched signals did not fail")
	}
}
