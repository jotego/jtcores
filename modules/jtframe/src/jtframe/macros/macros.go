/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package macros

import (
	"bufio"
	"errors"
	"fmt"
	"log"
	"math"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"jotego/jtframe/betas"
	"jotego/jtframe/common"

	"gopkg.in/yaml.v2"
)

// returns true if the .def file section changes
// each section is marked with [target-name]
// multiple valid targets can be listed separated with | as in [sidi|mister]
// Glob (use of * and ?) matching will select the current target
func extract_section(line string, target string, section *string) (bool, error) {
	if line[0] != '[' {
		return false, nil
	}
	idx := strings.Index(line, "]")
	if idx == -1 {
		return false, errors.New("Unclosed bracket. Expecting ]")
	}
	sections := strings.SplitSeq(strings.TrimSpace(line[1:idx]), "|")
	for name := range sections {
		*section = strings.TrimSpace(name)
		found, e := filepath.Match(*section, target)
		if found {
			*section = target
			return true, nil
		}
		if e != nil {
			return false, e
		}
	}
	return true, nil
}

func target_uses_dipbase(target string) bool {
	switch target {
	case "mist", "sidi", "neptuno":
		return true
	default:
		return false
	}
}

func check_integer(all_names ...string) error {
	for _, name := range all_names {
		if !IsInt(name) {
			value := "Empty string found."
			if v := Get(name); v != "" {
				value = "Found " + v
			}
			return fmt.Errorf("%s must be an integer. %s", name, value)
		}
	}
	return nil
}

func str2macro(a string) string {
	re := regexp.MustCompile("^[0-9]")
	if re.MatchString(a) {
		a = "_" + a
	}
	return strings.ToUpper(a)
}

// MakeMacros reads the target and core macros, derives the framework ones
// and validates the result. The macro table is a process-wide singleton.
func MakeMacros(core, target string, extra ...string) error {
	return MakeMacrosWithout(core, target, nil, extra...)
}

// MakeMacrosWithout removes the discarded macros before validating them
func MakeMacrosWithout(core, target string, discard []string, extra ...string) error {
	e := read_macros(core, target, extra...)
	if e != nil {
		return e
	}
	e = derive_macros(core, target)
	if e != nil {
		return e
	}
	Remove(discard...)
	return CheckMacros()
}

// command-line definitions go first, so release and debug lines see them,
// and again after the .def files, so they win over them
func read_macros(core, target string, extra ...string) error {
	macros = make(map[string]string)
	bare_macros = make(map[string]bool)
	AddKeyValPairs(extra...)
	e := read_target_macros(target, core)
	if e != nil {
		return e
	}
	e = parse_def(common.ConfigFilePath(core, "macros.def"), target)
	if e != nil {
		return e
	}
	AddKeyValPairs(extra...)
	return nil
}

// derive_macros adds the framework macros. The order matters: the clock
// macros need the defaults, and the regression removal needs the LF buffer
// decision of make_mr_lf_bram_macro
func derive_macros(core, target string) error {
	make_credits_pages(core)
	make_mr_lf_bram_macro(target)
	remove_lf_buffer_rotation_conflict()
	mem_managed := is_mem_managed(core)
	set_separator(target)
	// Adds a macro with the target name
	Set(target, "1")
	// Adds the CORENAME if missing. This macro is expected to exist in macros.def
	if !IsSet("CORENAME") {
		fmt.Fprintf(os.Stderr, "CORENAME not specified in cfg/macros.def. Defaults to %s\n", core)
	}
	// Memory templates require JTFRAME_MEMGEN
	if mem_managed {
		Set("JTFRAME_MEMGEN", "")
	}
	if uses_sdram_cache(core) {
		Set("JTFRAME_SDRAM_CACHE", "")
	}
	e := make_commit_macro()
	if e != nil {
		return e
	}
	if e = fill_defaults(core, target); e != nil {
		return e
	}
	make_gametop_macro()
	if IsSet("JTFRAME_VERTICAL") {
		Set("MISTER_FB", "")
	}
	prepare_input_record()
	clean_osd_macro()
	if e = check_colorw(); e != nil {
		return e
	}
	mclk, e := make_clocks(target)
	if e != nil {
		return e
	}
	warn_hsize_clock(core)
	e = set_hsize_params(mclk)
	if e != nil {
		return e
	}
	set_sdram_refresh_rate(int64(mclk))
	add_subcarrier_clk(int64(mclk))
	e = make_beta_macros(core, target)
	if e != nil {
		return e
	}
	remove_regression_without_hdmi(target)
	remove_regression_with_ddr_video(target)
	return nil
}

func remove_regression_without_hdmi(target string) {
	if target == "mister" && IsSet("MISTER_DEBUG_NOHDMI") {
		Remove(JTFRAME_REGRESSION)
	}
}

// The MiSTer capture writer owns the core's video DDR client. Cores that use
// DDR continuously for video (LF buffer in DDR or game DDR) have no room for
// it, so they lose regression. Must run after make_mr_lf_bram_macro.
func remove_regression_with_ddr_video(target string) {
	if target != "mister" {
		return
	}
	lf_ddr := IsSet("JTFRAME_LF_BUFFER") && !IsSet("JTFRAME_MR_LF_BRAM")
	if lf_ddr || IsSet("JTFRAME_MR_GAME_DDR") {
		Remove(JTFRAME_REGRESSION)
	}
}

func remove_lf_buffer_rotation_conflict() {
	if IsSet("JTFRAME_LF_BUFFER") && IsSet("JTFRAME_SDRAM_ROTATION") {
		Remove("JTFRAME_SDRAM_ROTATION")
	}
}

func make_mr_lf_bram_macro(target string) {
	if target == "mister" && IsSet("JTFRAME_LF_BUFFER") && IsSet("JTFRAME_VERTICAL") {
		Set("JTFRAME_MR_LF_BRAM", "")
	}
}

// Sections in target.def select a core, just as sections in macros.def select a target.
func read_target_macros(target, core string) error {
	fname := common.FrameworkPath("target", target, "target.def")
	if !common.FileExists(fname) {
		return nil
	}
	return parse_def(fname, core)
}

func parse_def(path string, target string) error {
	if path == "" {
		return nil
	}
	f, err := os.Open(path)
	if err != nil {
		return fmt.Errorf("Cannot open %s", path)
	}
	defer f.Close()
	scanner := bufio.NewScanner(f)
	scanner.Split(bufio.ScanLines)
	section := target
	linecnt := 0
	release := IsSet(JTFRAME_RELEASE)
	for scanner.Scan() {
		linecnt++
		line := strings.TrimSpace(scanner.Text())
		if len(line) == 0 || line[0] == '#' {
			continue
		}

		// parse new sections
		change, e := extract_section(line, target, &section)
		if change {
			continue
		}
		if e != nil {
			return fmt.Errorf("Malformed expression at line %d of file %s\n%w", linecnt, path, e)
		}
		if section != target {
			continue
		}

		// Look for keywords
		words := strings.SplitN(line, " ", 2)
		words[0] = strings.ToLower(words[0])
		if words[0] == "include" {
			// Include files are relative to the calling file,
			// unless they start with /
			slash := strings.LastIndex(path, "/")
			inc := words[1]
			if slash != -1 && inc[0] != '/' {
				inc = path[0:slash+1] + inc
			}
			if e := parse_def(inc, target); e != nil {
				return e
			}
			continue
		}
		// lines starting with debug are not parsed for release builds
		if words[0] == "debug" {
			if release {
				continue
			}
			line = line[5:] // remove the debug word from the line
		}
		// lines starting with release are only parsed for release builds
		if words[0] == "release" {
			if !release {
				continue
			}
			line = line[7:] // remove the release word from the line
		}
		words = strings.SplitN(line, "=", 2)
		key := strings.ToUpper(strings.TrimSpace(words[0]))
		// Removes key
		if key[0] == '-' {
			key = key[1:]
			Remove(key)
			continue
		}
		// macro set without content
		if len(words) == 1 {
			set_bare(key)
			continue
		}
		val := strings.TrimSpace(words[1])
		// += will concatenate string values or add up integer values
		if len(key) > 2 && key[len(key)-1] == '+' {
			key = key[0 : len(key)-1]
			if IsSet(key) {
				old := Get(key)
				oldint, err1 := strconv.ParseInt(old, 0, 64)
				newint, err2 := strconv.ParseInt(val, 0, 64)
				if err1 == nil && err2 == nil {
					// integer addition
					val = fmt.Sprintf("%d", oldint+newint)
				} else {
					// string concatenation
					val = old + val
				}
			}
		}
		Set(key, val)
	}
	return nil
}

func is_mem_managed(corename string) bool {
	f, e := os.Open(common.CorePath(corename, "cfg", "mem.yaml"))
	f.Close()
	return e == nil
}

func uses_sdram_cache(corename string) bool {
	visited := make(map[string]bool)
	return uses_sdram_cache_file(corename, "mem.yaml", visited)
}

func uses_sdram_cache_file(corename, filename string, visited map[string]bool) bool {
	type include_entry struct {
		Core string `yaml:"core"`
		File string `yaml:"file"`
	}
	type mem_probe struct {
		Include []include_entry `yaml:"include"`
		SDRAM   struct {
			Cache_lanes []any `yaml:"cache-lanes"`
		} `yaml:"sdram"`
	}
	fullname := common.ConfigFilePath(corename, filename)
	if visited[fullname] || !common.FileExists(fullname) {
		return false
	}
	visited[fullname] = true
	buf, err := os.ReadFile(fullname)
	if err != nil {
		return false
	}
	var probe mem_probe
	if err := yaml.Unmarshal(buf, &probe); err != nil {
		return false
	}
	if len(probe.SDRAM.Cache_lanes) > 0 {
		return true
	}
	for _, each := range probe.Include {
		core, file, ok := common.IncludedFile(corename, each.Core, each.File)
		if ok && uses_sdram_cache_file(core, file, visited) {
			return true
		}
	}
	return false
}

func set_separator(target string) {
	var separator string
	switch target {
	case "mist", "sidi", "neptuno":
		separator = ""
	case "mister", "sidi128":
		separator = "-;"
	}
	Set("SEPARATOR", separator)
}

func make_commit_macro() error {
	commit, e := common.GetCommit()
	if e != nil {
		return fmt.Errorf("Cannot retrieve git commit: %w", e)
	}
	Set("JTFRAME_COMMIT", commit)
	as_int, _ := strconv.ParseInt(commit, 16, 64)
	as_dec := fmt.Sprintf("%d", as_int)
	Set("JTFRAME_COMMIT_DEC", as_dec)
	return nil
}

func fill_defaults(core, target string) error {
	now, e := common.Now()
	if e != nil {
		return e
	}
	year, month, day := now.Date()
	default_values := map[string]string{
		str2macro(core):         "", // the core is always set
		"JTFRAME_180SHIFT":      "0",
		"JTFRAME_ARX":           "4",
		"JTFRAME_ARY":           "3",
		"JTFRAME_BUTTONS":       "2",
		"JTFRAME_COLORW":        "4",
		"JTFRAME_CREDITS_PAGES": "3",
		"JTFRAME_DEBUG_VPOS":    "4",
		"JTFRAME_DIALEMU_LEFT":  "5",
		"JTFRAME_DIPBASE":       "16",
		"JTFRAME_LF_HW":         "9",
		"JTFRAME_LF_VW":         "8",
		"JTFRAME_SHIFT":         "0",
		"JTFRAME_MR_FASTIO":     "0",
		"JTFRAME_SIGNED_SND":    "1",
		"JTFRAME_TIMESTAMP":     fmt.Sprintf("%d", now.Unix()),
		"CORENAME":              core,
		"DATE":                  fmt.Sprintf("%d%02d%02d", year%100, month, day),
		"TARGET":                target,
	}
	if IsSet("JTFRAME_JOY1_POS") {
		default_values["JTFRAME_DIPBASE"] = "20"
	}
	if !IsSet(JTFRAME_RELEASE) {
		default_values["JTFRAME_NO_ANALOGIZER"] = ""
	}
	for key, val := range default_values {
		if !IsSet(key) {
			Set(key, val)
		}
	}
	return nil
}

// Derives the number of 1 KiB credits pages from the 32-character rows in cfg/msg.
// Blank rows count because the message compiler emits a full row for each input line.
func make_credits_pages(core string) {
	msgpath := common.ConfigFilePath(core, "msg")
	data, err := os.ReadFile(msgpath)
	if err != nil {
		return
	}
	rows := strings.Count(string(data), "\n")
	if len(data) > 0 && data[len(data)-1] != '\n' {
		rows++
	}
	pages := max((rows+31)/32, 1)
	Set("JTFRAME_CREDITS_PAGES", strconv.Itoa(pages))
}

// Derives the GAMETOP module from the CORENAME if unspecified
func make_gametop_macro() {
	if !IsSet("GAMETOP") {
		gametop := Get("CORENAME") + "_game"
		if IsSet("JTFRAME_MEMGEN") {
			gametop = gametop + "_sdram"
		}
		gametop_lwr := strings.ToLower(gametop)
		Set("GAMETOP", gametop_lwr)
	}
}

// If JTFRAME_INPUT_RECORD exists, set the right NVRAM length
func prepare_input_record() {
	if IsSet("JTFRAME_INPUT_RECORD") {
		const JTFRAME_INPUT_RECORD_AW = 12 // 4kB of recording, up to 2048 key strokes
		Set("JTFRAME_IOCTL_RD", fmt.Sprintf("%d", 1<<JTFRAME_INPUT_RECORD_AW))
		Set("JTFRAME_INPUT_RECORD_AW", fmt.Sprintf("%d", JTFRAME_INPUT_RECORD_AW))
		if IsSet("JTFRAME_SHADOW") {
			fmt.Println("Macro JTFRAME_SHADOW deleted as JTFRAME_INPUT_RECORD is defined")
			Remove("JTFRAME_SHADOW")
		}
	}
}

func make_clocks(target string) (mclk int, e error) {
	// JTFRAME_PLL is defined as the PLL name
	// in the .def file. This will define that
	// name as a macro on its own too
	// The default values come from 27 MHz. Quartus builds the sidi128 PLLs
	// (target/sidi128/hdl/pllNNNN) with the same counters as the mist ones,
	// as the sidi128 fit reports show (Quartus 20.1.1, Cyclone 10 LP):
	// 6048 27*224/125=48.384 MHz, 6144 27*71/39=49.154 MHz,
	// 6293 27*41/22=50.318 MHz, 6671 27*87/44=53.386 MHz
	mclk = 48000000
	if pll, f := macros["JTFRAME_PLL"]; f {
		var freq int
		pll = strings.ToUpper(pll)
		switch pll {
		case "JTFRAME_PLL7159":
			freq = 7159090
		case "JTFRAME_PLL6048":
			switch target {
			case "mister":
				freq = 6047453 // ideally 6.048000
			default:
				freq = 6048000 // 27 MHz*224/125/8
			}
		case "JTFRAME_PLL6144":
			switch target {
			case "mister":
				freq = 6143465 // ideally 6.144000
			default:
				freq = 6144230 // 27 MHz*71/39/8
			}
		case "JTFRAME_PLL6293":
			switch target {
			case "mister":
				freq = 6293402 // ideally 6.293700
			default:
				freq = 6289772 // 27 MHz*41/22/8
			}
		case "JTFRAME_PLL6443":
			freq = 6442901
		case "JTFRAME_PLL6671":
			switch target {
			case "mister":
				freq = 6670673 // ideally 6.671000
			default:
				freq = 6673295 // 27 MHz*87/44/8
			}
		default:
			{
				Set(pll, "")
				khz, e := PLLkHz(pll)
				if e != nil {
					return 0, fmt.Errorf("JTFRAME: macro JTFRAME_PLL=%s is not well formed. It should contain the pixel clock in kHz", pll)
				}
				freq = khz * 1000
			}
		}
		mclk = freq * 8
		// Game Bub uses a 50 MHz reference and fractional MMCM feedback.
		// Set the system clock directly because the pixel rate is not integral.
		if target == "gamebub" && pll == "JTFRAME_PLL6293" {
			mclk = 50_312_500 // 50 MHz x 20.125 / 20
		}
		Set(pll, "") // define a macro with the PLL name
	} else {
		Set("JTFRAME_PLL6000", "")
	}
	if IsSet("JTFRAME_SDRAM96") {
		mclk *= 2
		if target == "gamebub" && IsSet("JTFRAME_PLL6000") {
			mclk = 96_022_727 // 50 MHz x 21.125 / 11
		}
	}
	Set("JTFRAME_MCLK", fmt.Sprintf("%d", mclk))
	return mclk, nil
}

// prevent the CORE_OSD from having two ;; in a row or starting with ;
func clean_osd_macro() {
	core_osd := Get("CORE_OSD")
	if len(core_osd) > 0 {
		if core_osd[0] == ';' {
			core_osd = core_osd[1:]
		}
		core_osd = strings.ReplaceAll(core_osd, ";;", ";")
		if core_osd[len(core_osd)-1] != ';' {
			core_osd = core_osd + ";"
		}
	} else {
		core_osd = ""
	}
	Set("CORE_OSD", core_osd)
}

func check_pxlclk() error {
	pxlclk, _ := strconv.Atoi(Get("JTFRAME_PXLCLK"))
	if pxlclk == 16 && !IsSet("JTFRAME_SDRAM96") {
		return fmt.Errorf("JTFRAME_PXLCLK=16 requires JTFRAME_SDRAM96")
	}
	return nil
}

func warn_hsize_clock(core string) {
	if core == "ngp" || core == "ngpc" || IsSet("JTFRAME_HSIZE_DIV") || IsSet("JTFRAME_PXLCLK") {
		return
	}
	log.Printf("WARNING: %s defines neither JTFRAME_HSIZE_DIV nor JTFRAME_PXLCLK; assuming nominal 6 MHz pixels. Define JTFRAME_HSIZE_DIV explicitly for a custom pixel clock.", core)
}

// jtframe_hretime regenerates the analogue pixel clock with a phase accumulator,
// so the re-timer needs the clk-to-pixel-clock ratio. It also needs a FIFO able
// to hold the peak lead between writer and reader, which is at most
// JTFRAME_WIDTH*8/JTFRAME_HSIZE_STEP samples (8 = the largest scale step).
func set_hsize_params(mclk int) error {
	if !IsSet("JTFRAME_HSIZE_STEP") {
		Set("JTFRAME_HSIZE_STEP", "64")
	}
	step, e := strconv.Atoi(Get("JTFRAME_HSIZE_STEP"))
	if e != nil || step < 16 || step&(step-1) != 0 {
		return fmt.Errorf("JTFRAME: JTFRAME_HSIZE_STEP must be a power of two of 16 or more, got %s", Get("JTFRAME_HSIZE_STEP"))
	}
	if IsSet("JTFRAME_HSIZE_DIV") {
		div, e := strconv.Atoi(Get("JTFRAME_HSIZE_DIV"))
		if e != nil || div < 2 {
			return fmt.Errorf("JTFRAME: JTFRAME_HSIZE_DIV must be an integer of at least 2")
		}
	} else {
		// JTFRAME_PXLCLK is the pixel frequency in MHz. The master clock is set
		// by the PLL so that mclk / div = PXLCLK MHz exactly, with div computed
		// against the nominal 48 MHz base (or 96 MHz with JTFRAME_SDRAM96).
		// Non-standard PLLs change mclk but keep the same divisor.
		base := 48
		if IsSet("JTFRAME_SDRAM96") {
			base = 96
		}
		div := base / 6 // default PXLCLK=6
		if IsSet("JTFRAME_PXLCLK") {
			mhz, e := strconv.Atoi(Get("JTFRAME_PXLCLK"))
			if e == nil && mhz > 0 && base%mhz == 0 {
				div = base / mhz
			}
		}
		Set("JTFRAME_HSIZE_DIV", fmt.Sprintf("%d", div))
	}

	width := 384
	w := Get("JTFRAME_WIDTH")
	if k := strings.LastIndex(w, "'"); k >= 0 && len(w) > k+2 {
		w = w[k+2:] // JTFRAME_WIDTH may already be a Verilog literal
	}
	if v, e := strconv.Atoi(w); e == nil && v > 0 {
		width = v
	}
	depth := 16
	for depth <= (width*8)/step {
		depth <<= 1
	}
	Set("JTFRAME_HSIZE_DEPTH", fmt.Sprintf("%d", depth))
	return nil
}

func check_colorw() error {
	// Do not accept less than 4bpp
	colorw, _ := strconv.Atoi(Get("JTFRAME_COLORW"))
	if colorw < 4 || colorw > 8 {
		return fmt.Errorf("JTFRAME: macro JTFRAME_COLORW must be between 4 and 8")
	}
	return nil
}

func set_sdram_refresh_rate(mclk int64) {
	const field_tested_for_years = float64(15625) // used until commit 91841df549070
	const compromise = field_tested_for_years * 2
	refresh_freq := compromise
	is_sdram_hot := mclk > 90000000
	if is_sdram_hot {
		refresh_freq = refresh_more_often(refresh_freq)
	}
	divider := float64(mclk) / refresh_freq
	bitwidth := int(math.Ceil(math.Log2(divider)))
	Set("JTFRAME_RFSH_WC", fmt.Sprintf("%d", bitwidth))
	Set("JTFRAME_RFSH_N", fmt.Sprintf("%d'd1", bitwidth))
	Set("JTFRAME_RFSH_M", fmt.Sprintf("%d'd%.0f", bitwidth, divider))
}

func refresh_more_often(freq float64) float64 {
	return freq * 2
}

func add_subcarrier_clk(mclk int64) {
	var pal, ntsc int64
	ntsc = ((315 << 32) / 88) * 1000000 / mclk
	pal = (443361875 << 32) / 100 / mclk
	Set("JTFRAME_PAL", fmt.Sprintf("%d", pal))
	Set("JTFRAME_NTSC", fmt.Sprintf("%d", ntsc))
	// burst length -- ntsc
	calc_len := func(subcarrier float64) int64 {
		ratio := float64(mclk) / subcarrier
		start := int64(3.7 * ratio)
		end := int64((9.0 + 3.7) * ratio)
		return (start << 10) | end
	}
	Set("JTFRAME_NTSC_LEN", fmt.Sprintf("%d", calc_len(315000000/88.0)))
	Set("JTFRAME_PAL_LEN", fmt.Sprintf("%d", calc_len(4433618.75)))
}

func make_beta_macros(core, target string) error {
	if !betas.IsBetaFor(core, target) {
		return nil
	}
	_, _, key, e := betas.Key()
	if e != nil {
		return e
	}
	Set("JTFRAME_UNLOCKKEY", fmt.Sprintf("%d", key))
	Set("BETA", "")
	return nil
}

func init() {
	macros = make(map[string]string)
}

var pll_khz_re = regexp.MustCompile("[0-9]+$")

// PLLkHz returns the pixel clock in kHz encoded in a JTFRAME_PLL value,
// such as jtframe_pll6000
func PLLkHz(pll string) (int, error) {
	khz := pll_khz_re.FindString(pll)
	if khz == "" {
		return 0, fmt.Errorf("JTFRAME_PLL=%s does not end in the pixel clock in kHz", pll)
	}
	return strconv.Atoi(khz)
}
