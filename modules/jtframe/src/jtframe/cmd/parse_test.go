/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import (
	"bytes"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

// parse --def takes a comma-separated list, as cfgstr --def does
func Test_parse_def_list(t *testing.T) {
	core := make_mem_test_core(t, mem_test_yaml)
	tpl := filepath.Join(t.TempDir(), "test.tpl")
	if e := os.WriteFile(tpl, []byte("{{.Macros.A}} {{.Macros.B}}"), 0644); e != nil {
		t.Fatal(e)
	}
	out := filepath.Join(t.TempDir(), "parsed")
	rootCmd.SetArgs([]string{"parse", core, tpl, "--target=mist", "--def", "A=1,B=2", "--output", out})
	if e := rootCmd.Execute(); e != nil {
		t.Fatal(e)
	}
	got, e := os.ReadFile(out)
	if e != nil {
		t.Fatal(e)
	}
	if string(got) != "1 2" {
		t.Errorf("got %q, expected \"1 2\"", got)
	}
}

// Without --output, parse writes to the standard output without truncating
// it, so a redirected file keeps what was written before. The test binary
// runs again with its standard output sent to a file
func Test_parse_stdout_appends(t *testing.T) {
	if os.Getenv("PARSE_STDOUT_HELPER") != "" {
		core := make_mem_test_core(t, mem_test_yaml)
		tpl := filepath.Join(t.TempDir(), "test.tpl")
		if e := os.WriteFile(tpl, []byte("{{.Macros.CORENAME}}\n"), 0644); e != nil {
			t.Fatal(e)
		}
		rootCmd.SetArgs([]string{"parse", core, tpl, "--target=mist"})
		if e := rootCmd.Execute(); e != nil {
			t.Fatal(e)
		}
		return
	}
	fname := filepath.Join(t.TempDir(), "stdout")
	if e := os.WriteFile(fname, []byte("before\n"), 0644); e != nil {
		t.Fatal(e)
	}
	f, e := os.OpenFile(fname, os.O_WRONLY|os.O_APPEND, 0644)
	if e != nil {
		t.Fatal(e)
	}
	defer f.Close()
	cmd := exec.Command(os.Args[0], "-test.run=^Test_parse_stdout_appends$")
	cmd.Env = append(os.Environ(), "PARSE_STDOUT_HELPER=1")
	var stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = f, &stderr
	if e := cmd.Run(); e != nil {
		t.Fatalf("%v\n%s", e, stderr.String())
	}
	got, _ := os.ReadFile(fname)
	expected := "before\nMEMTEST\n"
	if len(got) < len(expected) || string(got[:len(expected)]) != expected {
		t.Errorf("got %q, expected it to start with %q", got, expected)
	}
}

// parse definitions win over macros.def
func Test_parse_def_wins(t *testing.T) {
	core := make_mem_test_core(t, mem_test_yaml)
	tpl := filepath.Join(t.TempDir(), "test.tpl")
	if e := os.WriteFile(tpl, []byte("{{.Macros.CORENAME}} {{.Macros.JTFRAME_MCLK}}"), 0644); e != nil {
		t.Fatal(e)
	}
	out := filepath.Join(t.TempDir(), "parsed")
	rootCmd.SetArgs([]string{"parse", core, tpl, "--target=mist", "--def",
		"CORENAME=OVR,JTFRAME_SDRAM96", "--output", out})
	if e := rootCmd.Execute(); e != nil {
		t.Fatal(e)
	}
	got, e := os.ReadFile(out)
	if e != nil {
		t.Fatal(e)
	}
	// derived macros see the command line too: SDRAM96 doubles the clock
	if string(got) != "OVR 96000000" {
		t.Errorf("got %q, expected \"OVR 96000000\"", got)
	}
}
