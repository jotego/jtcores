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

func Test_toml_unknown_key_line(t *testing.T) {
	cases := map[string]string{
		"[parse]\nmain_setnames=[\"x\"]\n\n[dipsw]\nbase=17\n":             "line 5:",
		"[ROM]\nregions=[\n  {name=\"a\"},\n  {name=\"b\",lenght=4},\n]\n": "line 4:",
		"[global]\nauthor=[\"x\"]\n[typo]\nx=1\n":                          "line 3:",
		"# lenght = 1\n[ROM]\nregions=[{name=\"a\",lenght=4}]\n":           "line 3:",
	}
	for text, line := range cases {
		_, e := NewMRAcfgFromTOML(strings.NewReader(text))
		if e == nil || !strings.Contains(e.Error(), line) {
			t.Errorf("%q: the error should start with %s: %v", text, line, e)
		}
	}
}

func Test_toml_syntax_error_line(t *testing.T) {
	_, e := NewMRAcfgFromTOML(strings.NewReader("[global]\nauthor=[\"x\"]\n\n[header]\nfill=\n"))
	if e == nil || !strings.Contains(e.Error(), "line 5") {
		t.Errorf("the error should give line 5: %v", e)
	}
}

// keys match field names regardless of case, as they did with the
// TOML to JSON conversion used before
func Test_toml_key_case(t *testing.T) {
	text := "[Global]\nAUTHOR=[\"x\"]\n[PARSE]\nskip={Bootlegs=true}\n" +
		"[rom]\nregions=[{Name=\"a\",No_Offset=true}]\n"
	cfg, e := NewMRAcfgFromTOML(strings.NewReader(text))
	if e != nil {
		t.Fatal(e)
	}
	if len(cfg.Global.Author) != 1 || cfg.Global.Author[0] != "x" || !cfg.Parse.Skip.Bootlegs ||
		len(cfg.ROM.Regions) != 1 || cfg.ROM.Regions[0].Name != "a" || !cfg.ROM.Regions[0].No_offset {
		t.Errorf("keys were not matched regardless of case: %+v", cfg)
	}
}

func Test_toml_values(t *testing.T) {
	text := "[header]\nfill=0xff\n" +
		"[global]\nauthor=['''a\nb''', \"\"\"\\\n  c \\\n  d\"\"\", 'e']\n" +
		"[[ROM.regions]]\nname=\"x\"\nlen=0o17\n" +
		"[[ROM.regions]]\nname=\"y\"\nlen=0b101\n" +
		"[[ROM.regions]]\nname=\"z\"\nlen=1_000\n"
	cfg, e := NewMRAcfgFromTOML(strings.NewReader(text))
	if e != nil {
		t.Fatal(e)
	}
	if cfg.Header.Fill != 0xff {
		t.Errorf("hexadecimal value read as %d", cfg.Header.Fill)
	}
	author := []string{"a\nb", "c d", "e"}
	if strings.Join(cfg.Global.Author, "|") != strings.Join(author, "|") {
		t.Errorf("multiline strings read as %q", cfg.Global.Author)
	}
	lengths := []int{0o17, 0b101, 1000}
	for k, region := range cfg.ROM.Regions {
		if region.Len != lengths[k] {
			t.Errorf("region %s length read as %d", region.Name, region.Len)
		}
	}
}

func Test_toml_wrong_types(t *testing.T) {
	cases := []string{
		"[header]\nfill=1.0\n",
		"[header]\nfill=1979-05-27\n",
		"[global]\nauthor=[1979-05-27]\n",
		"[header]\ninfo=12\n",
		"[global]\nauthor=[\"a\"]\nauthor=[\"b\"]\n",
		"[ROM]\nregions=[{name=\"a\"}]\n[[ROM.regions]]\nname=\"b\"\n",
	}
	for _, text := range cases {
		if _, e := NewMRAcfgFromTOML(strings.NewReader(text)); e == nil {
			t.Errorf("%q should be rejected", text)
		}
	}
}
