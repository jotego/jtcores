/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package macros

import (
	"bytes"
	"log"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

func Test_set_sdram_refresh_rate(t *testing.T) {
	var mclk int64
	mclk = 48000000
	set_sdram_refresh_rate(mclk)
	if got, _ := macros["JTFRAME_RFSH_N"]; got != "11'd1" {
		t.Errorf("Bad JTFRAME_RFSH_N. Got %s", got)
	}
	if got, _ := macros["JTFRAME_RFSH_M"]; got != "11'd1536" {
		t.Errorf("Bad JTFRAME_RFSH_M. Got %s", got)
	}
	if got, _ := macros["JTFRAME_RFSH_WC"]; got != "11" {
		t.Errorf("Bad JTFRAME_RFSH_WC. Got %s", got)
	}
}

func Test_make_clocks_pll6443_sdram96(t *testing.T) {
	MakeFromMap(map[string]string{
		"JTFRAME_PLL":     "jtframe_pll6443",
		"JTFRAME_SDRAM96": "1",
	})
	if mclk := must_clocks(t, "mister"); mclk != 103086416 {
		t.Fatalf("Bad JTFRAME_MCLK for jtframe_pll6443 with SDRAM96. Got %d", mclk)
	}
	if !IsSet("JTFRAME_PLL6443") {
		t.Fatal("Expected JTFRAME_PLL6443 macro to be set")
	}
}

func Test_make_clocks_pll7000_sdram96(t *testing.T) {
	MakeFromMap(map[string]string{
		"JTFRAME_PLL":     "jtframe_pll7000",
		"JTFRAME_SDRAM96": "1",
	})
	mclk := must_clocks(t, "mister")
	if mclk != 112000000 {
		t.Fatalf("Bad JTFRAME_MCLK for jtframe_pll7000 with SDRAM96. Got %d", mclk)
	}
	if got := Get("JTFRAME_MCLK"); got != "112000000" {
		t.Fatalf("Bad JTFRAME_MCLK macro. Got %s", got)
	}
	if !IsSet("JTFRAME_PLL7000") {
		t.Fatal("Expected JTFRAME_PLL7000 macro to be set")
	}
}

// jtframe_pll5000 is exact on every target: 50*4/5 MHz on MiSTer and
// 27*40/27 MHz on the 27 MHz targets
func Test_make_clocks_pll5000_sdram96(t *testing.T) {
	MakeFromMap(map[string]string{
		"JTFRAME_PLL":     "jtframe_pll5000",
		"JTFRAME_SDRAM96": "1",
	})
	if mclk := must_clocks(t, "mister"); mclk != 80000000 {
		t.Fatalf("Bad JTFRAME_MCLK for jtframe_pll5000 with SDRAM96. Got %d", mclk)
	}
	if !IsSet("JTFRAME_PLL5000") {
		t.Fatal("Expected JTFRAME_PLL5000 macro to be set")
	}
}

func Test_make_clocks_pll6048(t *testing.T) {
	MakeFromMap(map[string]string{
		"JTFRAME_PLL": "jtframe_pll6048",
	})
	if mclk := must_clocks(t, "mister"); mclk != 48379624 {
		t.Fatalf("Bad JTFRAME_MCLK for jtframe_pll6048 on MiSTer. Got %d", mclk)
	}
	MakeFromMap(map[string]string{
		"JTFRAME_PLL": "jtframe_pll6048",
	})
	if mclk := must_clocks(t, "mist"); mclk != 48384000 {
		t.Fatalf("Bad JTFRAME_MCLK for jtframe_pll6048 on MiST. Got %d", mclk)
	}
	if !IsSet("JTFRAME_PLL6048") {
		t.Fatal("Expected JTFRAME_PLL6048 macro to be set")
	}
}

func Test_uses_sdram_cache(t *testing.T) {
	root := t.TempDir()
	t.Setenv("JTROOT", root)
	t.Setenv("CORES", filepath.Join(root, "cores"))
	cfg_dir := filepath.Join(root, "cores", "cachecore", "cfg")
	if err := os.MkdirAll(cfg_dir, 0o755); err != nil {
		t.Fatal(err)
	}
	main_mem := "include:\n  - file: cache.yaml\n"
	if err := os.WriteFile(filepath.Join(cfg_dir, "mem.yaml"), []byte(main_mem), 0o644); err != nil {
		t.Fatal(err)
	}
	cache_mem := "sdram:\n  cache-lanes:\n    - tiles:\n      cache: { blocks: 1, size: 1kB, data_width: 16 }\n      at: { length: 8MB }\n"
	if err := os.WriteFile(filepath.Join(cfg_dir, "cache.yaml"), []byte(cache_mem), 0o644); err != nil {
		t.Fatal(err)
	}
	if !uses_sdram_cache("cachecore") {
		t.Fatal("Expected cache-lane usage to be detected")
	}
}

func Test_make_credits_pages_boundaries(t *testing.T) {
	root := t.TempDir()
	t.Setenv("JTROOT", root)
	t.Setenv("CORES", filepath.Join(root, "cores"))
	msgpath := filepath.Join(root, "cores", "msgcore", "cfg", "msg")
	if err := os.MkdirAll(filepath.Dir(msgpath), 0o755); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct{ rows, pages int }{
		{0, 1}, {1, 1}, {32, 1}, {33, 2}, {96, 3}, {129, 5}, {512, 16}, {513, 17},
	} {
		contents := [][]byte{[]byte(strings.Repeat("\n", tc.rows))}
		if tc.rows > 0 {
			contents = append(contents, []byte(strings.Repeat("\n", tc.rows-1)+"row"))
		}
		for _, content := range contents {
			if err := os.WriteFile(msgpath, content, 0o644); err != nil {
				t.Fatal(err)
			}
			make_credits_pages("msgcore")
			if got := Get("JTFRAME_CREDITS_PAGES"); got != strconv.Itoa(tc.pages) {
				t.Fatalf("Expected %d pages for %d rows, got %s", tc.pages, tc.rows, got)
			}
			err := check_credits_pages()
			if tc.pages > 16 && err == nil {
				t.Fatalf("Expected %d pages to be rejected", tc.pages)
			}
			if tc.pages <= 16 && err != nil {
				t.Fatalf("Unexpected error for %d pages: %v", tc.pages, err)
			}
		}
	}
}

func Test_make_credits_pages_keeps_default_without_msg(t *testing.T) {
	root := t.TempDir()
	t.Setenv("JTROOT", root)
	t.Setenv("CORES", filepath.Join(root, "cores"))
	Set("JTFRAME_CREDITS_PAGES", "3")
	make_credits_pages("missing")
	if got := Get("JTFRAME_CREDITS_PAGES"); got != "3" {
		t.Fatalf("Expected the 3-page fallback without cfg/msg, got %s", got)
	}
}

func Test_check_macros_lf_buffer_ddrload_mister(t *testing.T) {
	MakeFromMap(map[string]string{
		"TARGET":             "mister",
		"JTFRAME_LF_BUFFER":  "1",
		"JTFRAME_LF_HW":      "9",
		"JTFRAME_LF_VW":      "8",
		"JTFRAME_MR_DDRLOAD": "1",
		"JTFRAME_WIDTH":      "320",
		"JTFRAME_HEIGHT":     "224",
	})
	if err := CheckMacros(); err != nil {
		t.Fatalf("Expected MiSTer lf-buffer DDR-load combination to be accepted: %v", err)
	}
}

func Test_check_macros_rejects_pll_tune_and_core_osd(t *testing.T) {
	MakeFromMap(map[string]string{
		"TARGET":           "mister",
		"JTFRAME_PLL_TUNE": "1",
		"CORE_OSD":         "ODF,Extra,Off,On;",
		"JTFRAME_WIDTH":    "320",
		"JTFRAME_HEIGHT":   "224",
	})
	if err := CheckMacros(); err == nil {
		t.Fatal("Expected JTFRAME_PLL_TUNE with CORE_OSD to be rejected")
	}
}

func Test_check_macros_accepts_pll_tune_with_empty_core_osd(t *testing.T) {
	MakeFromMap(map[string]string{
		"TARGET":             "mister",
		"JTFRAME_LF_BUFFER":  "1",
		"JTFRAME_LF_HW":      "9",
		"JTFRAME_LF_VW":      "8",
		"JTFRAME_MR_DDRLOAD": "1",
		"JTFRAME_PLL_TUNE":   "1",
		"CORE_OSD":           "",
		"JTFRAME_WIDTH":      "320",
		"JTFRAME_HEIGHT":     "224",
	})
	if err := CheckMacros(); err != nil {
		t.Fatalf("Expected an empty CORE_OSD with PLL tuning to be accepted: %v", err)
	}
}

func Test_check_macros_lf_buffer_vertical(t *testing.T) {
	MakeFromMap(map[string]string{
		"TARGET":            "mister",
		"JTFRAME_LF_BUFFER": "1",
		"JTFRAME_LF_HW":     "9",
		"JTFRAME_LF_VW":     "8",
		"JTFRAME_VERTICAL":  "1",
		"JTFRAME_WIDTH":     "320",
		"JTFRAME_HEIGHT":    "224",
	})
	if err := CheckMacros(); err != nil {
		t.Fatalf("Expected vertical lf-buffer combination to be accepted: %v", err)
	}
}

func Test_check_macros_lf_bram_requires_vertical(t *testing.T) {
	MakeFromMap(map[string]string{
		"TARGET":             "mister",
		"JTFRAME_LF_BUFFER":  "1",
		"JTFRAME_LF_HW":      "9",
		"JTFRAME_LF_VW":      "8",
		"JTFRAME_MR_LF_BRAM": "1",
		"JTFRAME_WIDTH":      "320",
		"JTFRAME_HEIGHT":     "224",
	})
	if err := CheckMacros(); err == nil {
		t.Fatal("Expected JTFRAME_MR_LF_BRAM without JTFRAME_VERTICAL to be rejected")
	}
}

func Test_make_mr_lf_bram_macro(t *testing.T) {
	MakeFromMap(map[string]string{
		"JTFRAME_LF_BUFFER": "1",
		"JTFRAME_VERTICAL":  "1",
	})
	make_mr_lf_bram_macro("mister")
	if !IsSet("JTFRAME_MR_LF_BRAM") {
		t.Fatal("Expected MiSTer vertical lf-buffer combination to select BRAM lf-buffer")
	}
}

func Test_check_macros_lf_buffer_vertical_pocket(t *testing.T) {
	MakeFromMap(map[string]string{
		"TARGET":            "pocket",
		"JTFRAME_LF_BUFFER": "1",
		"JTFRAME_LF_HW":     "9",
		"JTFRAME_LF_VW":     "8",
		"JTFRAME_VERTICAL":  "1",
		"JTFRAME_WIDTH":     "256",
		"JTFRAME_HEIGHT":    "224",
	})
	if err := CheckMacros(); err != nil {
		t.Fatalf("Expected non-MiSTer vertical lf-buffer combination to be accepted: %v", err)
	}
}

func Test_check_macros_lf_buffer_vertical_sidi128(t *testing.T) {
	MakeFromMap(map[string]string{
		"TARGET":            "sidi128",
		"JTFRAME_LF_BUFFER": "1",
		"JTFRAME_LF_HW":     "9",
		"JTFRAME_LF_VW":     "8",
		"JTFRAME_VERTICAL":  "1",
		"JTFRAME_WIDTH":     "256",
		"JTFRAME_HEIGHT":    "224",
	})
	if err := CheckMacros(); err != nil {
		t.Fatalf("Expected sidi128 vertical lf-buffer combination to be accepted: %v", err)
	}
}

func Test_check_macros_header_alignment(t *testing.T) {
	for _, test := range []struct {
		name   string
		header string
		valid  bool
	}{
		{"aligned", "4", true},
		{"zero", "0", true},
		{"misaligned", "1", false},
		{"nonnumeric", "bad", false},
	} {
		t.Run(test.name, func(t *testing.T) {
			MakeFromMap(map[string]string{
				"JTFRAME_HEADER": test.header,
				"JTFRAME_WIDTH":  "320",
				"JTFRAME_HEIGHT": "240",
				"JTFRAME_LF_HW":  "9",
				"JTFRAME_LF_VW":  "8",
			})
			err := CheckMacros()
			if test.valid && err != nil {
				t.Fatalf("Expected JTFRAME_HEADER=%s to be accepted: %v", test.header, err)
			}
			if !test.valid && err == nil {
				t.Fatalf("Expected JTFRAME_HEADER=%s to be rejected", test.header)
			}
		})
	}
}

func Test_remove_lf_buffer_rotation_conflict(t *testing.T) {
	MakeFromMap(map[string]string{
		"JTFRAME_LF_BUFFER":      "1",
		"JTFRAME_SDRAM_ROTATION": "1",
	})
	remove_lf_buffer_rotation_conflict()
	if IsSet("JTFRAME_SDRAM_ROTATION") {
		t.Fatal("Expected JTFRAME_SDRAM_ROTATION to be removed when LF buffer is enabled")
	}
}

func Test_keep_sdram_rotation_without_lf_buffer(t *testing.T) {
	MakeFromMap(map[string]string{
		"JTFRAME_SDRAM_ROTATION": "1",
	})
	remove_lf_buffer_rotation_conflict()
	if !IsSet("JTFRAME_SDRAM_ROTATION") {
		t.Fatal("Expected JTFRAME_SDRAM_ROTATION to remain when LF buffer is disabled")
	}
}

func Test_check_macros_rejects_sdram_xl_and_large(t *testing.T) {
	MakeFromMap(map[string]string{
		"TARGET":              "mister",
		"JTFRAME_SDRAM_XL":    "1",
		"JTFRAME_SDRAM_LARGE": "1",
		"JTFRAME_WIDTH":       "320",
		"JTFRAME_HEIGHT":      "224",
	})
	if err := CheckMacros(); err == nil {
		t.Fatal("Expected JTFRAME_SDRAM_XL with JTFRAME_SDRAM_LARGE to be rejected")
	}
}

func Test_check_macros_rejects_sdram_xl_ba_start(t *testing.T) {
	MakeFromMap(map[string]string{
		"TARGET":            "mister",
		"JTFRAME_SDRAM_XL":  "1",
		"JTFRAME_BA1_START": "0x100000",
		"JTFRAME_WIDTH":     "320",
		"JTFRAME_HEIGHT":    "224",
	})
	if err := CheckMacros(); err == nil {
		t.Fatal("Expected JTFRAME_SDRAM_XL with JTFRAME_BA1_START to be rejected")
	}
}

func Test_check_macros_game_ddr_mister(t *testing.T) {
	MakeFromMap(map[string]string{
		"TARGET":              "mister",
		"JTFRAME_MR_GAME_DDR": "1",
		"JTFRAME_LF_HW":       "9",
		"JTFRAME_LF_VW":       "9",
		"JTFRAME_WIDTH":       "512",
		"JTFRAME_HEIGHT":      "400",
	})
	if err := CheckMacros(); err != nil {
		t.Fatalf("Expected JTFRAME_MR_GAME_DDR on MiSTer to be accepted: %v", err)
	}
}

func Test_check_macros_game_ddr_conflicts(t *testing.T) {
	for _, name := range []string{"JTFRAME_VERTICAL", "JTFRAME_LF_BUFFER", "JTFRAME_MR_DDRLOAD"} {
		MakeFromMap(map[string]string{
			"TARGET":              "mister",
			"JTFRAME_MR_GAME_DDR": "1",
			"JTFRAME_LF_HW":       "9",
			"JTFRAME_LF_VW":       "9",
			"JTFRAME_WIDTH":       "512",
			"JTFRAME_HEIGHT":      "400",
			name:                  "1",
		})
		if err := CheckMacros(); err == nil || !strings.Contains(err.Error(), "JTFRAME_MR_GAME_DDR") {
			t.Fatalf("Expected JTFRAME_MR_GAME_DDR with %s to be rejected", name)
		}
	}
}

func Test_pixel_clock_16_requires_sdram96(t *testing.T) {
	for _, override := range []bool{false, true} {
		macros := map[string]string{
			"JTFRAME_PXLCLK": "16",
			"JTFRAME_LF_HW":  "9",
			"JTFRAME_LF_VW":  "9",
			"JTFRAME_WIDTH":  "512",
			"JTFRAME_HEIGHT": "400",
		}
		if override {
			macros["JTFRAME_HSIZE_DIV"] = "6"
		}
		MakeFromMap(macros)
		if err := CheckMacros(); err == nil || !strings.Contains(err.Error(), "JTFRAME_PXLCLK=16 requires JTFRAME_SDRAM96") {
			t.Fatalf("Expected JTFRAME_PXLCLK=16 without SDRAM96 to be rejected (override=%v), got %v", override, err)
		}
	}
	MakeFromMap(map[string]string{
		"JTFRAME_PXLCLK":  "16",
		"JTFRAME_SDRAM96": "1",
		"JTFRAME_LF_HW":   "9",
		"JTFRAME_LF_VW":   "9",
		"JTFRAME_WIDTH":   "512",
		"JTFRAME_HEIGHT":  "400",
	})
	if err := CheckMacros(); err != nil {
		t.Fatalf("Expected 16 MHz pixels with SDRAM96 to be accepted: %v", err)
	}
}

func Test_make_clocks_rejects_pixel_16_without_sdram96(t *testing.T) {
	MakeFromMap(map[string]string{
		"JTFRAME_PXLCLK":    "16",
		"JTFRAME_HSIZE_DIV": "6",
	})
	e := check_pxlclk()
	if e == nil || !strings.Contains(e.Error(), "JTFRAME_PXLCLK=16 requires JTFRAME_SDRAM96") {
		t.Fatalf("Expected 16 MHz without SDRAM96 to be rejected, got %v", e)
	}
	MakeFromMap(map[string]string{
		"JTFRAME_PXLCLK":  "16",
		"JTFRAME_SDRAM96": "1",
	})
	if got := must_clocks(t, "mister"); got != 96000000 {
		t.Fatalf("Expected 96 MHz clock with valid 16 MHz pixel setup, got %d", got)
	}
}

func must_clocks(t *testing.T, target string) int {
	t.Helper()
	mclk, e := make_clocks(target)
	if e != nil {
		t.Fatal(e)
	}
	return mclk
}

// broken macros.def files and settings are returned as errors
func Test_make_macros_errors(t *testing.T) {
	def := filepath.Join(t.TempDir(), "macros.def")
	os.WriteFile(def, []byte("[mister\nFOO=1\n"), 0644)
	if e := parse_def(def, "mister"); e == nil || !strings.Contains(e.Error(), "Malformed expression") {
		t.Errorf("Expected a malformed section error, got %v", e)
	}
	if e := parse_def(def+".missing", "mister"); e == nil {
		t.Error("Expected an error for a missing file")
	}
	if e := MakeMacros("gng", "mister", "JTFRAME_COLORW=9"); e == nil || !strings.Contains(e.Error(), "JTFRAME_COLORW") {
		t.Errorf("Expected a JTFRAME_COLORW error, got %v", e)
	}
	MakeFromMap(map[string]string{"JTFRAME_HSIZE_STEP": "20"})
	if e := set_hsize_params(48000000); e == nil {
		t.Error("Expected a JTFRAME_HSIZE_STEP error")
	}
	MakeFromMap(map[string]string{"JTFRAME_PLL": "jtframe_pllbad"})
	if _, e := make_clocks("mister"); e == nil {
		t.Error("Expected a malformed JTFRAME_PLL error")
	}
}

func Test_hsize_explicit_divisor(t *testing.T) {
	MakeFromMap(map[string]string{
		"JTFRAME_SDRAM96":   "1",
		"JTFRAME_HSIZE_DIV": "14",
		"JTFRAME_WIDTH":     "384",
	})
	set_hsize_params(112000000)
	if Get("JTFRAME_HSIZE_DIV") != "14" || Get("JTFRAME_HSIZE_DEPTH") != "64" {
		t.Fatal("CPS3 native pixel ratio or FIFO depth changed")
	}
}

func Test_hsize_missing_ratio_warning(t *testing.T) {
	var output bytes.Buffer
	previous := log.Writer()
	log.SetOutput(&output)
	defer log.SetOutput(previous)
	for _, tc := range []struct {
		core   string
		values map[string]string
		warn   bool
	}{
		{"custom", map[string]string{}, true},
		{"custom", map[string]string{"JTFRAME_SDRAM96": "1"}, true},
		{"custom", map[string]string{"JTFRAME_PXLCLK": "8"}, false},
		{"cps3", map[string]string{"JTFRAME_HSIZE_DIV": "14"}, false},
		{"custom", map[string]string{"JTFRAME_HSIZE_DIV": "14", "JTFRAME_PXLCLK": "8"}, false},
		{"ngp", map[string]string{}, false},
		{"ngpc", map[string]string{}, false},
	} {
		MakeFromMap(tc.values)
		output.Reset()
		warn_hsize_clock(tc.core)
		warned := strings.Contains(output.String(), "WARNING: "+tc.core+" defines neither JTFRAME_HSIZE_DIV nor JTFRAME_PXLCLK")
		if warned != tc.warn {
			t.Fatalf("Unexpected warning for %s %v: %s", tc.core, tc.values, output.String())
		}
		set_hsize_params(48000000)
		if tc.warn {
			want := "8"
			if IsSet("JTFRAME_SDRAM96") {
				want = "16"
			}
			if Get("JTFRAME_HSIZE_DIV") != want {
				t.Fatalf("Warning changed legacy divisor: got %s, want %s", Get("JTFRAME_HSIZE_DIV"), want)
			}
		}
	}
}

func Test_pixel_divider_preserves_pll_frequency(t *testing.T) {
	for _, tc := range []struct {
		pll     string
		div     string
		doubled bool
		want    int
	}{
		{"jtframe_pll6125", "7", false, 49000000},
		{"jtframe_pll7000", "8", false, 56000000},
		{"jtframe_plle6048", "9", false, 54432000},
		{"jtframe_plle6048", "18", true, 108864000},
	} {
		t.Run(tc.pll+"/"+tc.div, func(t *testing.T) {
			values := map[string]string{"JTFRAME_PLL": tc.pll, "JTFRAME_PXLCLK": "6", "JTFRAME_PXL_DIV": tc.div}
			if tc.doubled {
				values["JTFRAME_SDRAM96"] = "1"
			}
			MakeFromMap(values)
			got := must_clocks(t, "mister")
			if got != tc.want {
				t.Fatalf("clock = %d, want %d", got, tc.want)
			}
			if e := set_hsize_params(got); e != nil {
				t.Fatal(e)
			}
			if Get("JTFRAME_HSIZE_DIV") != tc.div {
				t.Fatalf("horizontal divider = %s, want %s", Get("JTFRAME_HSIZE_DIV"), tc.div)
			}
		})
	}
}

func Test_source_overrides(t *testing.T) {
	t.Setenv("SOURCE_DATE_EPOCH", "0")
	t.Setenv("JTFRAME_SOURCE_COMMIT", "abcdef0123")
	old_macros, old_bare := macros, bare_macros
	t.Cleanup(func() { macros, bare_macros = old_macros, old_bare })
	macros = make(map[string]string)
	bare_macros = make(map[string]bool)
	make_commit_macro()
	fill_defaults("gng", "mister")
	expected := map[string]string{
		"DATE":               "700101",
		"JTFRAME_TIMESTAMP":  "0",
		"JTFRAME_COMMIT":     "abcdef0",
		"JTFRAME_COMMIT_DEC": "180150000",
	}
	for key, val := range expected {
		if got := macros[key]; got != val {
			t.Errorf("%s=%s, wanted %s", key, got, val)
		}
	}
}

// JTFRAME_MCLK follows the PLL that each target compiles: MiSTer derives it
// from 50 MHz (target/mister/hdl/pllNNNN), mist, sidi, neptuno and pocket
// from 27 MHz (target/mist/hdl/pllNNNN). The sidi128 PLLs ask for exact
// ratios, but its fit reports show Quartus builds them with the mist
// counters, so sidi128 shares the 27 MHz values
func Test_make_clocks_per_target(t *testing.T) {
	for _, tc := range []struct {
		pll    string
		target string
		mclk   int
	}{
		{"jtframe_pll6048", "mister", 6047453 * 8},
		{"jtframe_pll6144", "mister", 6143465 * 8},
		{"jtframe_pll6293", "mister", 6293402 * 8},
		{"jtframe_pll6671", "mister", 6670673 * 8},
		{"jtframe_pll6048", "mist", 6048000 * 8},
		{"jtframe_pll6144", "mist", 6144230 * 8},
		{"jtframe_pll6293", "mist", 6289772 * 8},
		{"jtframe_pll6671", "mist", 6673295 * 8},
		{"jtframe_pll6671", "sidi", 6673295 * 8},
		{"jtframe_pll6671", "neptuno", 6673295 * 8},
		{"jtframe_pll6671", "pocket", 6673295 * 8},
		{"jtframe_pll6048", "sidi128", 6048000 * 8},
		{"jtframe_pll6144", "sidi128", 6144230 * 8},
		{"jtframe_pll6293", "sidi128", 6289772 * 8},
		{"jtframe_pll6671", "sidi128", 6673295 * 8},
		{"jtframe_pll5000", "mister", 40000000},
		{"jtframe_pll5000", "mist", 40000000},
		{"jtframe_pll5000", "sidi", 40000000},
		{"jtframe_pll5000", "neptuno", 40000000},
		{"jtframe_pll5000", "pocket", 40000000},
		{"jtframe_pll5000", "sidi128", 40000000},
	} {
		MakeFromMap(map[string]string{"JTFRAME_PLL": tc.pll})
		if got := must_clocks(t, tc.target); got != tc.mclk {
			t.Errorf("%s on %s: JTFRAME_MCLK=%d, expected %d", tc.pll, tc.target, got, tc.mclk)
		}
	}
}

// MakeMacros passes the target as given on the command line
func Test_make_macros_mister_pll(t *testing.T) {
	if e := MakeMacros("fround", "mister"); e != nil { // JTFRAME_PLL=jtframe_pll6144
		t.Fatal(e)
	}
	if got := Get("JTFRAME_MCLK"); got != "49147720" {
		t.Errorf("fround on MiSTer: JTFRAME_MCLK=%s, expected 49147720", got)
	}
}
