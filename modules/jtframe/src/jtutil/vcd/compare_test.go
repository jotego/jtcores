/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package vcd

import (
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const compare_test_header = `$timescale 1ps $end
$scope module TOP $end
$var wire 8 ! a [7:0] $end
$upscope $end
$enddefinitions $end
#0
$dumpvars
b0 !
$end
`

func compare_test_stdout(t *testing.T, run func()) string {
	r, w, e := os.Pipe()
	if e != nil {
		t.Fatal(e)
	}
	original := os.Stdout
	os.Stdout = w
	run()
	os.Stdout = original
	w.Close()
	out, _ := io.ReadAll(r)
	return string(out)
}

func TestCompare_reports_differences_below_the_mismatch_limit(t *testing.T) {
	dir := t.TempDir()
	a := filepath.Join(dir, "a.vcd")
	b := filepath.Join(dir, "b.vcd")
	os.WriteFile(a, []byte(compare_test_header+"#10\nb1 !\n#20\nb10 !\n#30\nb100 !\n#40\nb101 !\n#50\nb110 !\n#60\nb110 !\n"), 0644)
	os.WriteFile(b, []byte(compare_test_header+"#10\nb11 !\n#20\nb10 !\n#30\nb100 !\n#40\nb101 !\n#50\nb110 !\n#60\nb110 !\n"), 0644)
	out := compare_test_stdout(t, func() {
		Compare([]string{a, b}, "a", CmpArgs{Mismatch_n: 10})
	})
	if strings.Count(out, "Mismatch") != 1 || strings.Contains(out, "No differences found") {
		t.Fatalf("unexpected report:\n%s", out)
	}
}
