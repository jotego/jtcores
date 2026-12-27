/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import (
	"os"
	"path/filepath"
	"reflect"
	"syscall"
	"testing"
)

func TestManualRegressionCores(t *testing.T) {
	cores, e := manual_regression_cores([]string{"cps1", "kiwi", "cps1"})
	if e != nil || !reflect.DeepEqual(cores, []string{"cps1", "kiwi"}) {
		t.Errorf("got %v, %v", cores, e)
	}
	if _, e = manual_regression_cores([]string{"cps1", "../kiwi"}); e == nil {
		t.Error("a path was accepted as a core name")
	}
}

func TestRegression_modes_are_exclusive(t *testing.T) {
	flags := regressionCmd.Flags()
	defer func() {
		regression_accept, regression_reject = nil, nil
		flags.Lookup("accept").Changed = false
		flags.Lookup("reject").Changed = false
	}()
	if e := flags.Parse([]string{"--accept", "x", "--reject", "y"}); e != nil {
		t.Fatal(e)
	}
	if e := regressionCmd.ValidateFlagGroups(); e == nil {
		t.Fatal("--accept and --reject were accepted together")
	}
}

func TestRegressionAcceptSharesTheLog(t *testing.T) {
	defer syscall.Umask(syscall.Umask(0077))
	jotego := t.TempDir()
	t.Setenv("JOTEGO", jotego)
	game := filepath.Join(jotego, "regression", "aaa", "a1")
	if e := os.MkdirAll(filepath.Join(game, "new"), 0750); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(filepath.Join(game, "new", "frame_00000100.png"), []byte("png"), 0640); e != nil {
		t.Fatal(e)
	}
	defer func() { regression_accept = nil }()
	regression_accept = []string{"a1"}
	if e := run_regression_cmd(regressionCmd, nil); e != nil {
		t.Fatal(e)
	}
	info, e := os.Stat(filepath.Join(game, "log"))
	if e != nil {
		t.Fatal(e)
	}
	if info.Mode() != 0660 {
		t.Errorf("the game log is %v, want 0660", info.Mode())
	}
}
