/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package update

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// broken .jtupdate files are returned as errors
func Test_broken_jtupdate(t *testing.T) {
	for text, want := range map[string]string{
		"[a\n":       "Malformed",
		"[foo:a]\n":  "Unrecognized keyword",
		"dangling\n": "Dangling",
		"[a]\n[a]\n": "already been defined",
	} {
		fname := filepath.Join(t.TempDir(), ".jtupdate")
		os.WriteFile(fname, []byte(text), 0644)
		f, _ := os.Open(fname)
		cfg := Config{groups: make(Groups), customs: make(Customs)}
		e := parse_cfgfile(&cfg, f)
		f.Close()
		if e == nil || !strings.Contains(e.Error(), want) {
			t.Errorf("%q: expected %q, got %v", text, want, e)
		}
	}
	cfg := Config{CoreList: "nosuchcore"}
	if e := parse_args(&cfg, t.TempDir()); e == nil {
		t.Error("Expected an error for a missing core")
	}
}
