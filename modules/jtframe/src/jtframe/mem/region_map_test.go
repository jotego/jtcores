/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 26-11-2026 */

package mem

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"jotego/jtframe/macros"
)

// region_cfg parses a mem.yaml sample as ParseFile does and attaches the
// [header] offset.regions list
func region_cfg(t *testing.T, sample string, regions ...string) *MemConfig {
	t.Helper()
	var cfg MemConfig
	if e := unmarshal([]byte(sample), &cfg); e != nil {
		t.Fatal(e)
	}
	delete_optional(&cfg)
	cfg.normalize_sdram_banks()
	cfg.header_regions = regions
	return &cfg
}

func expect_region_error(t *testing.T, sample, want string, mac map[string]string, regions ...string) {
	t.Helper()
	old := macros.CopyToMap()
	defer macros.MakeFromMap(old)
	macros.MakeFromMap(mac)
	cfg := region_cfg(t, sample, regions...)
	e := cfg.make_region_map()
	if e == nil {
		t.Fatalf("expected an error containing %q", want)
	}
	if !strings.Contains(e.Error(), want) {
		t.Fatalf("wrong error\n\t%v\nwant\n\t%s", e, want)
	}
}

const region_snd_bus = "    - buses:\n        - { name: snd, addr_width: 19, offset: SND_OFFSET, region: audiocpu }\n"

// Rule 1: the region must be listed in the TOML
func Test_region_map_rejects_unknown_region(t *testing.T) {
	sample := "sdram:\n  banks:\n" + region_snd_bus +
		"    - buses:\n        - { name: pcm, addr_width: 18, region: samples }\n"
	expect_region_error(t, sample, "SDRAM bus pcm claims region samples, which is not listed", nil, "audiocpu", "oki")
}

func Test_region_map_requires_header_regions(t *testing.T) {
	sample := "sdram:\n  banks:\n" + region_snd_bus
	expect_region_error(t, sample, "require [header] offset.regions", nil)
	expect_region_error(t, "download:\n  prom: [ firmware ]\n"+sample, "require [header] offset.regions", nil)
}

// Rule 2: every listed region is claimed or in download.prom
func Test_region_map_rejects_unclaimed_region(t *testing.T) {
	sample := "sdram:\n  banks:\n" + region_snd_bus
	expect_region_error(t, sample, "region oki of [header] offset.regions is neither claimed", nil, "audiocpu", "oki")
	// download.prom alone also enables the check
	sample = "download:\n  prom: [ firmware ]\nsdram:\n  banks:\n    - buses:\n        - { name: snd, addr_width: 19 }\n"
	expect_region_error(t, sample, "region audiocpu of [header] offset.regions is neither claimed", nil, "audiocpu", "firmware")
}

func Test_region_map_rejects_claimed_prom(t *testing.T) {
	sample := "download:\n  prom: [ audiocpu ]\nsdram:\n  banks:\n" + region_snd_bus
	expect_region_error(t, sample, "region audiocpu is listed in download.prom and claimed by SDRAM bus snd", nil, "audiocpu")
}

// Rule 3
func Test_region_map_rejects_bank_disagreement(t *testing.T) {
	sample := "sdram:\n  banks:\n" +
		"    - buses:\n        - { name: obj, addr_width: 22, data_width: 32, region: gfx }\n" +
		"    - buses:\n        - { name: scr, addr_width: 22, data_width: 32, region: gfx }\n"
	expect_region_error(t, sample, "region gfx is claimed by SDRAM buses obj (bank 0, offset \"\") and scr (bank 1, offset \"\")", nil, "gfx")
}

func Test_region_map_rejects_offset_disagreement(t *testing.T) {
	sample := "sdram:\n  banks:\n    - buses:\n" +
		"        - { name: obj, addr_width: 22, data_width: 32, region: gfx, offset: GFX_OFFSET }\n" +
		"        - { name: scr, addr_width: 22, data_width: 32, region: gfx }\n"
	expect_region_error(t, sample, "Bank and offset must agree", nil, "gfx")
}

func Test_region_map_rejects_rw_claim(t *testing.T) {
	sample := "sdram:\n  banks:\n    - buses:\n        - { name: ram, addr_width: 19, rw: true, region: audiocpu }\n"
	expect_region_error(t, sample, "SDRAM bus ram is read/write and cannot claim region audiocpu", nil, "audiocpu")
}

func Test_region_map_rejects_gfx_sort(t *testing.T) {
	sample := "sdram:\n  banks:\n    - buses:\n        - { name: obj, addr_width: 22, data_width: 32, gfx_sort: hhvvv, region: gfx }\n"
	expect_region_error(t, sample, "SDRAM bus obj uses gfx_sort", nil, "gfx")
	// also on a bus that claims no region: the gfx*_en ranges assume the legacy layout
	sample = "sdram:\n  banks:\n" + region_snd_bus +
		"    - buses:\n        - { name: obj, addr_width: 22, data_width: 32, gfx_sort: hhvvv }\n"
	expect_region_error(t, sample, "SDRAM bus obj uses gfx_sort", nil, "audiocpu")
	sample = "download:\n  prom: [ firmware ]\nsdram:\n  banks:\n" +
		"    - buses:\n        - { name: obj, addr_width: 22, data_width: 32, gfx_sort: hhvvv }\n"
	expect_region_error(t, sample, "SDRAM bus obj uses gfx_sort", nil, "firmware")
}

func Test_region_map_rejects_sdram_xl(t *testing.T) {
	sample := "sdram:\n  banks:\n" + region_snd_bus
	expect_region_error(t, sample, "not supported with JTFRAME_SDRAM_XL", map[string]string{"JTFRAME_SDRAM_XL": ""}, "audiocpu")
}

func Test_region_map_rejects_offset_expression(t *testing.T) {
	sample := "sdram:\n  banks:\n    - buses:\n        - { name: snd, addr_width: 19, offset: \"SND_OFFSET+1\", region: audiocpu }\n"
	expect_region_error(t, sample, "its offset must be a parameter name", nil, "audiocpu")
}

func Test_region_map_rejects_cache_lanes(t *testing.T) {
	sample := "download:\n  prom: [ firmware ]\nsdram:\n  cache-lanes:\n    - { name: main, data_width: 16, blocks: { count: 2, size: 1kB } }\n"
	expect_region_error(t, sample, "cannot be used with sdram.cache-lanes", nil, "firmware")
}

// Rule 4: interleave
func interleave_sample(bank0, bank1 int, ilv0, ilv1, extra string) string {
	sample := "sdram:\n  banks:\n"
	for k := 0; k < 4; k++ {
		sample += "    - buses:\n        - { name: dummy" + string(rune('0'+k)) + ", addr_width: 10 }\n"
		if k == bank0 {
			sample += "        - { name: obj0, addr_width: 24, data_width: 32, region: { name: gfx, interleave: " + ilv0 + " }" + extra + " }\n"
		}
		if k == bank1 {
			sample += "        - { name: obj1, addr_width: 24, data_width: 32, region: { name: gfx, interleave: " + ilv1 + " } }\n"
		}
	}
	return sample
}

var large_sdram = map[string]string{"JTFRAME_SDRAM_LARGE": ""}

func Test_region_map_rejects_interleave_with_offset(t *testing.T) {
	sample := interleave_sample(2, 3, "8MB", "8MB", ", offset: GFX_OFFSET")
	expect_region_error(t, sample, "SDRAM bus obj0 claims region gfx with interleave, so it cannot have an offset", large_sdram, "gfx")
}

func Test_region_map_rejects_interleave_size_mismatch(t *testing.T) {
	sample := interleave_sample(2, 3, "8MB", "4MB", "")
	expect_region_error(t, sample, "The interleave size must agree", large_sdram, "gfx")
}

func Test_region_map_rejects_interleave_single_bank(t *testing.T) {
	sample := interleave_sample(2, 2, "8MB", "8MB", "")
	expect_region_error(t, sample, "interleaved region gfx must be claimed in two adjacent banks, but it is claimed in banks [2]", large_sdram, "gfx")
}

func Test_region_map_rejects_interleave_distant_banks(t *testing.T) {
	sample := interleave_sample(1, 3, "8MB", "8MB", "")
	expect_region_error(t, sample, "interleaved region gfx must be claimed in two adjacent banks, but it is claimed in banks [1 3]", large_sdram, "gfx")
}

func Test_region_map_rejects_interleave_three_banks(t *testing.T) {
	sample := interleave_sample(1, 2, "8MB", "8MB", "") +
		"        - { name: obj2, addr_width: 24, data_width: 32, region: { name: gfx, interleave: 8MB } }\n"
	expect_region_error(t, sample, "must be claimed in two adjacent banks, but it is claimed in banks [1 2 3]", large_sdram, "gfx")
}

func Test_region_map_rejects_interleave_mixed_claims(t *testing.T) {
	sample := interleave_sample(2, 3, "8MB", "8MB", "") +
		"        - { name: scr, addr_width: 24, data_width: 32, region: gfx }\n"
	expect_region_error(t, sample, "region gfx is claimed by SDRAM bus obj0 with interleave 8MB and by bus scr without it", large_sdram, "gfx")
	sample = "sdram:\n  banks:\n    - buses:\n        - { name: scr, addr_width: 24, data_width: 32, region: gfx }\n" +
		"    - buses:\n        - { name: obj, addr_width: 24, data_width: 32, region: { name: gfx, interleave: 8MB } }\n"
	expect_region_error(t, sample, "region gfx is claimed by SDRAM bus obj with interleave 8MB and by bus scr without it", large_sdram, "gfx")
}

func Test_region_map_rejects_interleave_sizes(t *testing.T) {
	expect_region_error(t, interleave_sample(2, 3, "3MB", "3MB", ""), "which is not a power of two", large_sdram, "gfx")
	expect_region_error(t, interleave_sample(2, 3, "1B", "1B", ""), "It must be between 2 bytes and the bank size", large_sdram, "gfx")
	expect_region_error(t, interleave_sample(2, 3, "16MB", "16MB", ""), "It must be between 2 bytes and the bank size (16777216 bytes)", large_sdram, "gfx")
	expect_region_error(t, interleave_sample(2, 3, "8MB", "8MB", ""), "It must be between 2 bytes and the bank size (8388608 bytes)", nil, "gfx")
}

func Test_region_map_rejects_too_many_entries(t *testing.T) {
	regions := []string{"r0", "r1", "r2", "r3", "r4", "r5", "r6", "r7", "r8"}
	sample := "download:\n  prom: [ r0, r1, r2, r3, r4, r5, r6, r7, r8 ]\n"
	expect_region_error(t, sample, "lists 9 regions, but SDRAM bus region and download.prom support at most 8", nil, regions...)
}

// Rule 6: no keys, no map
func Test_region_map_not_used(t *testing.T) {
	cfg := region_cfg(t, "sdram:\n  banks:\n    - buses:\n        - { name: snd, addr_width: 19 }\n", "audiocpu", "oki")
	if e := cfg.make_region_map(); e != nil {
		t.Fatal(e)
	}
	if cfg.Region_map.Enabled {
		t.Fatal("the region map should not be enabled")
	}
	cfg.Core = "test"
	cfg.Gfx4, cfg.Gfx8, cfg.Gfx16, cfg.Gfx16b, cfg.Gfx16c = "1'b0;", "1'b0;", "1'b0;", "1'b0;", "1'b0;"
	cfg.Balut, cfg.BalutEntries, cfg.Lutsh = 1, 2, 10
	var verilog strings.Builder
	if e := get_game_sdram_template(t).Execute(&verilog, cfg); e != nil {
		t.Fatal(e)
	}
	if out := verilog.String(); strings.Contains(out, "BALUT_MAP") || !strings.Contains(out, ".BALUT_REVERSE( 0 ),\n`ifdef JTFRAME_SDRAM_XL") {
		t.Fatalf("unexpected download parameters\n%s", out)
	}
}

// A fragment shared by two cores: each one is generated with its own TOML.
// The base core lacks firmware, so download.prom ignores it
const region_frag_yaml = `params:
  - { name: SND_OFFSET, value: "23'h38_0000" }
download:
  prom: [ firmware ]
sdram:
  banks:
    - buses:
        - { name: snd, addr_width: 19, offset: SND_OFFSET, region: audiocpu }
    - buses:
        - { name: gfx0, when:   [ILV], addr_width: 24, data_width: 32, region: { name: gfx, interleave: 8MB } }
        - { name: gfx,  unless: [ILV], addr_width: 23, data_width: 32, region: gfx }
        - { name: obj,  unless: [ILV], addr_width: 23, data_width: 32, region: gfx }
    - buses:
        - { name: gfx1, when:   [ILV], addr_width: 24, data_width: 32, region: { name: gfx, interleave: 8MB } }
        - { name: aux,  addr_width: 18 }
`

func write_text_file(t *testing.T, path, content string) {
	t.Helper()
	if e := os.MkdirAll(filepath.Dir(path), 0o755); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(path, []byte(content), 0o644); e != nil {
		t.Fatal(e)
	}
}

func header_toml(regions string) string {
	return "[header]\nfill=0xff\noffset={ bits=10, regions=[" + regions + "], reverse=true }\n"
}

func parse_region_core(t *testing.T, core string, mac map[string]string) *MemConfig {
	t.Helper()
	macros.MakeFromMap(mac)
	var cfg MemConfig
	if e := ParseFile(core, "mem.yaml", &cfg); e != nil {
		t.Fatal(e)
	}
	if e := bankOffset(&cfg, core); e != nil {
		t.Fatal(e)
	}
	if e := cfg.make_region_map(); e != nil {
		t.Fatal(e)
	}
	return &cfg
}

func Test_region_map_included_fragment(t *testing.T) {
	root := t.TempDir()
	t.Setenv("JTROOT", root)
	cores := filepath.Join(root, "cores")
	t.Setenv("CORES", cores)
	write_text_file(t, filepath.Join(cores, "base", "cfg", "frag.yaml"), region_frag_yaml)
	write_text_file(t, filepath.Join(cores, "base", "cfg", "mem.yaml"), "include:\n  - { file: frag.yaml }\n")
	write_text_file(t, filepath.Join(cores, "base", "cfg", "mame2mra.toml"), header_toml(`"audiocpu","gfx"`))
	write_text_file(t, filepath.Join(cores, "derived", "cfg", "mem.yaml"), "include:\n  - { core: base, file: frag.yaml }\n")
	write_text_file(t, filepath.Join(cores, "derived", "cfg", "mame2mra.toml"), header_toml(`"audiocpu","gfx","firmware"`))
	old := macros.CopyToMap()
	defer macros.MakeFromMap(old)
	const snd_ofs = "{ 27'd0,27'd0,27'd0,27'd0,27'd0,27'd0,27'd0,{{(27-SDRAMW){1'b0}},SND_OFFSET[SDRAMW-2:0],1'b0} }"
	for _, tc := range []struct {
		core          string
		mac           map[string]string
		ba, prom, ilv string
		comment       string
	}{
		{
			core: "base", mac: map[string]string{"JTFRAME_HEADER": "64"},
			ba:   "{ 3'd0,3'd0,3'd0,3'd0,3'd0,3'd0,3'd1,3'd0 }",
			prom: "8'b00000000", ilv: "{ 5'd0,5'd0,5'd0,5'd0,5'd0,5'd0,5'd0,5'd0 }",
			comment: "0 audiocpu: bank 0 @ SND_OFFSET; 1 gfx: bank 1",
		},
		{
			core: "derived", mac: map[string]string{"ILV": "", "JTFRAME_SDRAM_LARGE": "", "JTFRAME_HEADER": "64"},
			ba:   "{ 3'd0,3'd0,3'd0,3'd0,3'd0,3'd0,3'd1,3'd0 }",
			prom: "8'b00000100", ilv: "{ 5'd0,5'd0,5'd0,5'd0,5'd0,5'd0,5'd23,5'd0 }",
			comment: "0 audiocpu: bank 0 @ SND_OFFSET; 1 gfx: bank 1/2 interleaved by bit 23; 2 firmware: PROM",
		},
	} {
		t.Run(tc.core, func(t *testing.T) {
			cfg := parse_region_core(t, tc.core, tc.mac)
			rmap := cfg.Region_map
			if !rmap.Enabled || cfg.Balut != 1 || cfg.BalutEntries != len(rmap.Entries) {
				t.Fatalf("region map not enabled or wrong length: %+v", rmap)
			}
			if rmap.BA != tc.ba || rmap.OFS != snd_ofs || rmap.PROM != tc.prom || rmap.ILV != tc.ilv || rmap.Comment != tc.comment {
				t.Fatalf("wrong tables\n\tBA   %s\n\tOFS  %s\n\tPROM %s\n\tILV  %s\n\t%s", rmap.BA, rmap.OFS, rmap.PROM, rmap.ILV, rmap.Comment)
			}
		})
	}
}

func Test_MakeRegionMap_exported(t *testing.T) {
	var none MemConfig
	if e := none.MakeRegionMap([]string{"maincpu"}); e != nil || none.Region_map.Enabled {
		t.Fatalf("a core without region must leave the map disabled: %v", e)
	}
	sample := "sdram:\n  banks:\n    - buses:\n        - { name: main, addr_width: 20, region: maincpu }\n    - buses:\n        - { name: gfx, addr_width: 20, region: gfx }\n"
	cfg := region_cfg(t, sample)
	if e := cfg.MakeRegionMap([]string{"maincpu", "gfx"}); e != nil {
		t.Fatal(e)
	}
	if !cfg.Region_map.Enabled || len(cfg.Region_map.Entries) != 2 || cfg.Region_map.Entries[1].Bank != 1 {
		t.Fatalf("wrong map %+v", cfg.Region_map)
	}
}
