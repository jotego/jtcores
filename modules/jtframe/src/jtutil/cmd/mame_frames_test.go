/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import (
	"os"
	"path/filepath"
	"syscall"
	"testing"

	"jtutil/regression"
)

func TestMameFramesSharesResults(t *testing.T) {
	defer syscall.Umask(syscall.Umask(0077))
	dir := t.TempDir()
	t.Setenv("JOTEGO", dir)
	t.Setenv("JTROOT", dir)
	if e := os.MkdirAll(filepath.Join(dir, "regression"), 0750); e != nil {
		t.Fatal(e)
	}
	defer func(mame string) { mame_frames_opts.MAME = mame }(mame_frames_opts.MAME)
	mame_frames_opts.MAME = "true"
	if e := run_mame_frames_cmd(mameFramesCmd, nil); e != nil {
		t.Fatal(e)
	}
	if mask := syscall.Umask(0077); mask != regression.Umask {
		t.Errorf("the umask is %04o, want %04o", mask, regression.Umask)
	}
}
