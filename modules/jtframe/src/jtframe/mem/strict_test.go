/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mem

import (
	"strings"
	"testing"
)

// every section of mem.yaml rejects keys that match no field
func Test_unknown_keys_rejected(t *testing.T) {
	cases := map[string]string{
		"typo: 1\n":                                                  "typo",
		"sdram:\n  bursts: 64\n":                                     "bursts",
		"sdram:\n  banks:\n    - { bus: [] }\n":                      "bus",
		"bram:\n  - { name: a, ioctl: { saved: true } }\n":           "saved",
		"bram:\n  - { name: a, dual_port: { name: b, wr: true } }\n": "wr",
		"bram:\n  - { name: a, rom: { offst: 0 } }\n":                "offst",
		"bram:\n  - { name: a, prom_offset: 4 }\n":                   "prom_offset",
		"audio:\n  channels:\n    - { name: fm, gian: 1 }\n":         "gian",
		"audio:\n  pcb:\n    - { machine: a, gains: 1 }\n":           "gains",
		"audio:\n  fracw: 3\n":                                       "fracw",
		"clocks:\n  clk48:\n    - { div: 2, output: [cen] }\n":       "output",
		"clocks:\n  clk48:\n    - { div: 2, khz: 3 }\n":              "khz",
		"include:\n  - { game: x }\n":                                "game",
		"params:\n  - { name: x, val: 1 }\n":                         "val",
		"ports:\n  - { name: x, output: true }\n":                    "output",
		"core: x\n": "core",
		"sdram:\n  cache-lanes:\n    - { name: c, blocks: { select: [ { cnt: 2 } ] } }\n": "cnt",
	}
	for yaml_text, key := range cases {
		var cfg MemConfig
		e := unmarshal([]byte(yaml_text), &cfg)
		if e == nil {
			t.Errorf("%q should be rejected", yaml_text)
		} else if !strings.Contains(e.Error(), "field "+key+" not found") {
			t.Errorf("%q: the error does not name the key %s: %v", yaml_text, key, e)
		}
	}
}

func Test_duplicate_keys_rejected(t *testing.T) {
	var cfg MemConfig
	if e := unmarshal([]byte("game: a\ngame: b\n"), &cfg); e == nil {
		t.Error("a repeated key must be rejected")
	}
}

// mem.yaml is read again after its include files. Keys already present in a
// map of the configuration are not repeated keys
func Test_read_twice(t *testing.T) {
	text := []byte("clocks:\n  clk48:\n    - { freq: 6M, outputs: [ cen6 ] }\n")
	var cfg MemConfig
	for k := 0; k < 2; k++ {
		if e := unmarshal(text, &cfg); e != nil {
			t.Fatalf("pass %d: %v", k, e)
		}
	}
	if len(cfg.Clocks["clk48"]) != 1 {
		t.Errorf("wrong clocks after the second pass: %v", cfg.Clocks)
	}
}
