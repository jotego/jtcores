/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */
package mra

import (
	"bytes"
	"os"
	"path/filepath"
	"testing"
)

// a clone without its own .nvm file takes that of its parent
func TestNvramFileFallsBackToParent(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("JTROOT", dir)
	t.Setenv("CORES", filepath.Join(dir, "cores"))
	cfg := filepath.Join(dir, "cores", "core", "cfg")
	if e := os.MkdirAll(cfg, 0775); e != nil {
		t.Fatal(e)
	}
	parent, own := []byte{1, 2, 3}, []byte{4, 5}
	if e := os.WriteFile(filepath.Join(cfg, "parent.nvm"), parent, 0664); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(filepath.Join(cfg, "own.nvm"), own, 0664); e != nil {
		t.Fatal(e)
	}
	for _, tc := range []struct {
		name, cloneof string
		want          []byte
	}{
		{"parent", "", parent},
		{"clone", "parent", parent},
		{"own", "parent", own},
	} {
		got, e := nvram_file(&MachineXML{Name: tc.name, Cloneof: tc.cloneof}, "core")
		if e != nil || !bytes.Equal(got, tc.want) {
			t.Errorf("%s: got % x, err %v; want % x", tc.name, got, e, tc.want)
		}
	}
	if _, e := nvram_file(&MachineXML{Name: "other"}, "core"); e == nil {
		t.Error("a machine without .nvm file must return an error")
	}
}
