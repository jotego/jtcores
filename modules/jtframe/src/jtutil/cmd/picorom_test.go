/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 6-12-2026 */

package cmd

import (
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"jtutil/picorom"
	"jtutil/picorom/bustest"
)

type fake_power struct{ on *bool }

func (p fake_power) Status() (picorom.PowerState, error) { return picorom.PowerState{On: p.on}, nil }
func (p fake_power) Set(on bool) (picorom.PowerState, error) {
	return picorom.PowerState{On: &on}, nil
}
func (p fake_power) Describe() string { return "test switch" }

// keep_picorom_args restores the command flags after a test changes them
func keep_picorom_args(t *testing.T) {
	saved := picorom_args
	t.Cleanup(func() { picorom_args = saved })
}

func capture_stdout(t *testing.T, f func()) string {
	r, w, e := os.Pipe()
	if e != nil {
		t.Fatal(e)
	}
	old := os.Stdout
	os.Stdout = w
	f()
	os.Stdout = old
	w.Close()
	out, _ := io.ReadAll(r)
	return string(out)
}

func TestPicoromRequireOff(t *testing.T) {
	keep_picorom_args(t)
	on, off := true, false
	if e := require_off(fake_power{on: &on}); e == nil || !strings.Contains(e.Error(), "test switch") {
		t.Errorf("powered PCB: %v", e)
	}
	if e := require_off(fake_power{on: &off}); e != nil {
		t.Error(e)
	}
	picorom_args.yes = true
	if e := require_off(fake_power{}); e != nil {
		t.Errorf("--yes accepts an unknown power state: %v", e)
	}
}

func TestPicoromLab(t *testing.T) {
	keep_picorom_args(t)
	t.Setenv("JOTEGO", "")
	if _, e := load_lab(); e == nil || !strings.Contains(e.Error(), "--lab") {
		t.Errorf("no JOTEGO and no --lab: %v", e)
	}
	picorom_args.lab = filepath.Join(t.TempDir(), "picorom.yaml")
	lab, power, e := load_lab_power()
	if e != nil || len(lab.Units) != 0 || !strings.Contains(power.Describe(), "manual") {
		t.Errorf("a missing lab file gives manual power: %v", e)
	}
	picorom_args.bench = true // skip the power check
	if e := run_picorom_load(nil, []string{"image.bin"}); e == nil || !strings.Contains(e.Error(), "NAME=IMAGE") {
		t.Errorf("load argument without a unit name: %v", e)
	}
	if _, e := bustest_test([]string{"core"}); e == nil {
		t.Error("bustest needs <core> <set>")
	}
}

func TestPicoromFormat(t *testing.T) {
	if dash("") != "-" || dash("x") != "x" || ok_str(true) != "OK" || ok_str(false) != "MISMATCH" {
		t.Error("dash/ok_str")
	}
	c := func(v float64) *float64 { return &v }
	br := func(name, access string, v *float64) bustest.BracketResult {
		return bustest.BracketResult{Bracket: bustest.Bracket{Case: name, Access: access}, Cycles: v}
	}
	out := capture_stdout(t, func() {
		print_cycles([]bustest.BracketResult{br("baseline", "none", c(26)), br("rom", "read.w", c(42.5)),
			br("baseline", "none", c(26.004)), br("rom", "read.w", nil)})
	})
	want := "  baseline none          26.00 / 26.00\n  rom read.w             42.50 / n/a\n"
	if out != want {
		t.Errorf("print_cycles:\n%q\nwant\n%q", out, want)
	}
}

// only show takes the core alone; the other bus tests need <core> <set>
func Test_bustest_args(t *testing.T) {
	bt, _, e := rootCmd.Find([]string{"picorom", "bustest"})
	if e != nil {
		t.Fatal(e)
	}
	for _, sub := range bt.Commands() {
		one := sub.Args(sub, []string{"core"})
		if (sub.Name() == "show") != (one == nil) {
			t.Errorf("bustest %s with one argument: %v", sub.Name(), one)
		}
		if e := sub.Args(sub, []string{"core", "set"}); e != nil {
			t.Errorf("bustest %s with two arguments: %v", sub.Name(), e)
		}
	}
}
