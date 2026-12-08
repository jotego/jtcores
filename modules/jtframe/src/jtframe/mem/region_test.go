/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 26-11-2026 */

package mem

import (
	"path/filepath"
	"strings"
	"testing"

	"gopkg.in/yaml.v2"
)

func bus_with_region(region string) string {
	return "sdram:\n  banks:\n    - buses:\n        - { name: snd, addr_width: 19, region: " + region + " }\n"
}

func Test_SDRAMBus_Region_Scalar(t *testing.T) {
	var cfg MemConfig
	if e := yaml.Unmarshal([]byte(bus_with_region("audiocpu")), &cfg); e != nil {
		t.Fatal(e)
	}
	r := cfg.SDRAM.Banks[0].Buses[0].Region
	if r.Name != "audiocpu" || r.Interleave_bytes != 0 || !r.Defined() {
		t.Fatalf("Wrong scalar region: %+v", r)
	}
}

func Test_SDRAMBus_Region_Map(t *testing.T) {
	var cfg MemConfig
	if e := yaml.Unmarshal([]byte(bus_with_region("{ name: gfx, interleave: 8MB }")), &cfg); e != nil {
		t.Fatal(e)
	}
	r := cfg.SDRAM.Banks[0].Buses[0].Region
	if r.Name != "gfx" || r.Interleave_bytes != 8<<20 || r.Interleave != "8MB" {
		t.Fatalf("Wrong map region: %+v", r)
	}
	if e := yaml.Unmarshal([]byte(bus_with_region("{ name: gfx }")), &cfg); e != nil {
		t.Fatal(e)
	}
	if r = cfg.SDRAM.Banks[0].Buses[0].Region; r.Name != "gfx" || r.Interleave_bytes != 0 {
		t.Fatalf("Wrong map region without interleave: %+v", r)
	}
}

func Test_SDRAMBus_Without_Region(t *testing.T) {
	var cfg MemConfig
	sample := "sdram:\n  banks:\n    - buses:\n        - { name: snd, addr_width: 19 }\n"
	if e := yaml.Unmarshal([]byte(sample), &cfg); e != nil {
		t.Fatal(e)
	}
	if cfg.SDRAM.Banks[0].Buses[0].Region.Defined() {
		t.Fatal("Region should not be defined")
	}
}

func Test_SDRAMBus_Region_Rejections(t *testing.T) {
	cases := map[string]string{
		"{ name: gfx, interleave: 0 }":        "greater than zero",
		"{ name: gfx, interleave: 8GB }":      "interleave",
		"{ name: gfx, interleave: lots }":     "interleave",
		"{ name: gfx, stripe: 8MB }":          "Unexpected field stripe in bus region",
		"{ interleave: 8MB }":                 "region name cannot be empty",
		"\"\"":                                "region name cannot be empty",
		"[ gfx, oki ]":                        "region must be",
	}
	for region, want := range cases {
		var cfg MemConfig
		e := yaml.Unmarshal([]byte(bus_with_region(region)), &cfg)
		if e == nil {
			t.Errorf("region %s should be rejected", region)
		} else if !strings.Contains(e.Error(), want) {
			t.Errorf("region %s: wrong error %v, want %s", region, e, want)
		}
	}
}

func Test_Download_Prom(t *testing.T) {
	var cfg MemConfig
	if e := yaml.Unmarshal([]byte("download:\n  noswab: true\n  prom: [ firmware, key ]\n"), &cfg); e != nil {
		t.Fatal(e)
	}
	if len(cfg.Download.Prom) != 2 || cfg.Download.Prom[0] != "firmware" || cfg.Download.Prom[1] != "key" || !cfg.Download.Noswab {
		t.Fatalf("Wrong download: %+v", cfg.Download)
	}
}

func Test_Download_Rejections(t *testing.T) {
	cases := map[string]string{
		"download:\n  prom: firmware\n":       "",
		"download:\n  prom: [ \"\" ]\n":        "cannot be empty",
		"download:\n  proms: [ firmware ]\n":  "Unexpected field proms in download",
	}
	for sample, want := range cases {
		var cfg MemConfig
		e := yaml.Unmarshal([]byte(sample), &cfg)
		if e == nil {
			t.Errorf("%q should be rejected", sample)
		} else if !strings.Contains(e.Error(), want) {
			t.Errorf("%q: wrong error %v, want %s", sample, e, want)
		}
	}
}

// A download section in the main file merges with the one of an included file
func Test_Download_Include_Merge(t *testing.T) {
	root := t.TempDir()
	t.Setenv("JTROOT", root)
	t.Setenv("CORES", filepath.Join(root, "cores"))
	cfg_dir := filepath.Join(root, "cores", "test", "cfg")
	write_text_file(t, filepath.Join(cfg_dir, "frag.yaml"), "download:\n  pre_addr: true\n  prom: [ firmware ]\n")
	write_text_file(t, filepath.Join(cfg_dir, "mem.yaml"), "include:\n  - { file: frag.yaml }\ndownload:\n  post_addr: true\n")
	var cfg MemConfig
	if e := ParseFile("test", "mem.yaml", &cfg); e != nil {
		t.Fatal(e)
	}
	dl := cfg.Download
	if !dl.Pre_addr || !dl.Post_addr || dl.Post_data || len(dl.Prom) != 1 || dl.Prom[0] != "firmware" {
		t.Fatalf("download keys did not merge: %+v", dl)
	}
	// a list in the main file replaces that of the fragment
	write_text_file(t, filepath.Join(cfg_dir, "mem.yaml"), "include:\n  - { file: frag.yaml }\ndownload:\n  prom: [ key ]\n")
	cfg = MemConfig{}
	if e := ParseFile("test", "mem.yaml", &cfg); e != nil {
		t.Fatal(e)
	}
	dl = cfg.Download
	if !dl.Pre_addr || len(dl.Prom) != 1 || dl.Prom[0] != "key" {
		t.Fatalf("download.prom of the main file should replace the fragment's: %+v", dl)
	}
}
