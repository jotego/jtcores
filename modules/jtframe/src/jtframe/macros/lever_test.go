/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package macros

import (
	"os"
	"path/filepath"
	"testing"
)

func Test_check_lever(t *testing.T) {
	for _, tc := range []struct {
		lever, buttons string
		ok             bool
	}{
		{"", "3", true},
		{"1", "2", true},
		{"3", "3", true},
		{"0", "3", false},
		{"4", "3", false},
		{"gear", "3", false},
	} {
		m := map[string]string{"JTFRAME_BUTTONS": tc.buttons}
		if tc.lever != "" {
			m["JTFRAME_LEVER"] = tc.lever
		}
		MakeFromMap(m)
		if e := check_lever(); (e == nil) != tc.ok {
			t.Errorf("JTFRAME_LEVER=%q JTFRAME_BUTTONS=%s: error=%v, want ok=%v", tc.lever, tc.buttons, e, tc.ok)
		}
	}
}

// a bare JTFRAME_LEVER must not silently mean button 1
func Test_check_lever_bare(t *testing.T) {
	MakeFromMap(map[string]string{"JTFRAME_BUTTONS": "3"})
	AddKeyValPairs("JTFRAME_LEVER")
	if check_lever() == nil {
		t.Error("bare JTFRAME_LEVER from the command line accepted")
	}
	AddKeyValPairs("JTFRAME_LEVER=1")
	if e := check_lever(); e != nil {
		t.Errorf("JTFRAME_LEVER=1 rejected: %v", e)
	}
	def := filepath.Join(t.TempDir(), "macros.def")
	for _, tc := range []struct {
		text string
		ok   bool
	}{
		{"JTFRAME_LEVER\n", false},
		{"JTFRAME_LEVER=2\n", true},
		{"JTFRAME_LEVER\nJTFRAME_LEVER=2\n", true},
		{"JTFRAME_LEVER=2\n-JTFRAME_LEVER\nJTFRAME_LEVER\n", false},
	} {
		if e := os.WriteFile(def, []byte(tc.text), 0o644); e != nil {
			t.Fatal(e)
		}
		MakeFromMap(map[string]string{"JTFRAME_BUTTONS": "3"})
		parse_def(def, "mister")
		if e := check_lever(); (e == nil) != tc.ok {
			t.Errorf("macros.def %q: error=%v, want ok=%v", tc.text, e, tc.ok)
		}
	}
}
