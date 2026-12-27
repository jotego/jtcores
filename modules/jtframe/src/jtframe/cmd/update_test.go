/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import (
	"bytes"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// run_update runs jtframe with the given arguments in a new test process,
// as update reads os.Args and may exit
func run_update(t *testing.T, args ...string) (string, error) {
	root := t.TempDir()
	if e := os.MkdirAll(filepath.Join(root, "cores", "gng", "cfg"), 0755); e != nil {
		t.Fatal(e)
	}
	cmd := exec.Command(os.Args[0], "-test.run=^Test_update_helper$")
	cmd.Env = append(os.Environ(), "UPDATE_HELPER_ARGS="+strings.Join(args, "\n"),
		"JTROOT="+root, "CORES="+filepath.Join(root, "cores"))
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	e := cmd.Run()
	return stdout.String() + stderr.String(), e
}

func Test_update_helper(t *testing.T) {
	args := os.Getenv("UPDATE_HELPER_ARGS")
	if args == "" {
		return
	}
	os.Args = append([]string{"jtframe"}, strings.Split(args, "\n")...)
	rootCmd.SetArgs(os.Args[1:])
	if e := rootCmd.Execute(); e != nil {
		t.Fatal(e)
	}
}

// Arguments after -- go to jtcore, with cores given as arguments or with --cores
func Test_update_extra_args(t *testing.T) {
	for _, args := range [][]string{
		{"update", "gng", "--target", "mister", "--", "--foo", "-d", "BAR"},
		{"update", "--cores", "gng", "--target", "mister", "--", "--foo", "-d", "BAR"},
	} {
		out, e := run_update(t, args...)
		if e != nil {
			t.Fatalf("%v: %v\n%s", args, e, out)
		}
		if !strings.Contains(out, "jtframe mra gng\n") || strings.Contains(out, "mra --foo") {
			t.Errorf("%v: wrong core list\n%s", args, out)
		}
		if strings.Count(out, "--foo -d BAR") != 1 || !strings.Contains(out, "jtcore gng -mister") {
			t.Errorf("%v: jtcore does not get the extra arguments once\n%s", args, out)
		}
	}
}

// The root flags work with update
func Test_update_verbose(t *testing.T) {
	out, e := run_update(t, "-v", "update", "gng", "--target", "mister")
	if e != nil || !strings.Contains(out, "jtcore gng -mister") {
		t.Errorf("%v\n%s", e, out)
	}
}
