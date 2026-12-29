/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package common

import (
	"os"
	"path/filepath"
	"testing"
)

func Test_GameModule(t *testing.T) {
	root := t.TempDir()
	t.Setenv("JTROOT", root)
	t.Setenv("CORES", filepath.Join(root, "cores"))
	for core, text := range map[string]string{
		"derived": "include:\n  - core: base\ngame: base\n",
		"base":    "audio:\n  rsum: 1k\n",
		"wrong":   "game: [\n",
	} {
		dir := filepath.Join(root, "cores", core, "cfg")
		if e := os.MkdirAll(dir, 0o775); e != nil {
			t.Fatal(e)
		}
		if e := os.WriteFile(filepath.Join(dir, "mem.yaml"), []byte(text), 0o664); e != nil {
			t.Fatal(e)
		}
	}
	for core, want := range map[string]string{"derived": "base", "base": "base", "nomem": "nomem"} {
		got, e := GameModule(core)
		if e != nil || got != want {
			t.Errorf("%s: got %q, %v, want %q", core, got, e, want)
		}
	}
	if _, e := GameModule("wrong"); e == nil {
		t.Error("expected an error for a broken mem.yaml")
	}
}
