/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"strings"
	"testing"
)

// keys that no code reads used to be ignored
func Test_toml_unknown_keys_rejected(t *testing.T) {
	cases := map[string]string{
		"[parse]\nmain=\"x\"\n":                    "main",
		"[features]\nbeta=true\n":                  "features",
		"[cheat]\nenable=true\n":                   "enable",
		"[dipsw]\nbase=17\n":                       "base",
		"[ROM]\nregions=[{name=\"a\",lenght=4}]\n": "lenght",
		"[typo]\nx=1\n":                            "typo",
	}
	for text, key := range cases {
		_, e := NewMRAcfgFromTOML(strings.NewReader(text))
		if e == nil {
			t.Errorf("%q should be rejected", text)
		} else if !strings.Contains(e.Error(), `unknown field "`+key+`"`) {
			t.Errorf("%q: the error does not name the key %s: %v", text, key, e)
		}
	}
}

func Test_toml_known_keys_accepted(t *testing.T) {
	_, e := NewMRAcfgFromTOML(strings.NewReader("[parse]\nmain_setnames=[\"x\"]\n"))
	if e != nil {
		t.Error(e)
	}
}
