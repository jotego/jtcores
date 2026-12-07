/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func Test_is_vcd_file(t *testing.T) {
	dir := t.TempDir()
	vcd_name := filepath.Join(dir, "debug.vcd")
	csv_name := filepath.Join(dir, "debug.csv")
	if e := os.WriteFile(vcd_name, []byte("\n$date\n$end\n"), 0o644); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(csv_name, []byte("PC,A\n0001,02\n"), 0o644); e != nil {
		t.Fatal(e)
	}
	if !is_vcd_file(vcd_name) {
		t.Fatal("expected VCD file to be detected")
	}
	if is_vcd_file(csv_name) {
		t.Fatal("expected CSV file not to be detected as VCD")
	}
}

// an unknown CPU is an error that lists every supported name
func Test_makeMAME_unknown(t *testing.T) {
	e := makeMAME("nocpu")
	if e == nil {
		t.Fatal("an unknown CPU must be an error")
	}
	for _, each := range mame_trace_scripts {
		for _, name := range each.names {
			if !strings.Contains(e.Error(), name) {
				t.Errorf("%s is missing from %q", name, e.Error())
			}
		}
	}
}
