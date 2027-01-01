/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package macros

import (
	"fmt"
	"maps"
	"slices"
	"strconv"
	"strings"
)

const JTFRAME_RELEASE = "JTFRAME_RELEASE"
const JTFRAME_CREDITS = "JTFRAME_CREDITS"
const JTFRAME_REGRESSION = "JTFRAME_REGRESSION"

const HEADER_BLOCK = 4

var macros map[string]string

// macros defined without a value (FOO instead of FOO=1). Their value is "1"
var bare_macros = make(map[string]bool)

type MacroEnabled struct {
	When   []string `yaml:"when"`
	Unless []string `yaml:"unless"`
}

func IsSet(name string) (set bool) {
	_, set = macros[name]
	return set
}

func Get(name string) (value string) {
	value, _ = macros[name]
	return value
}

func GetInt(name string) int {
	as_string, _ := macros[name]
	if as_string == "" {
		return 0
	}
	value, e := strconv.ParseInt(as_string, 0, 64)
	if e != nil {
		panic(fmt.Errorf("Tried to parse macro %s=%s as integer", name, as_string))
	}
	return int(value)
}

func IsInt(name string) bool {
	val := Get(name)
	if val == "" {
		return false
	}
	_, e := strconv.ParseInt(val, 0, 64)
	return e == nil
}

func Set(name, value string) {
	macros[strings.ToUpper(name)] = value
	delete(bare_macros, strings.ToUpper(name))
}

// sets a macro defined without a value, as in "FOO" instead of "FOO=1"
func set_bare(name string) {
	Set(name, "1")
	bare_macros[strings.ToUpper(name)] = true
}

// IsBare reports whether the macro was defined without a value
func IsBare(name string) bool {
	return bare_macros[strings.ToUpper(name)]
}

func Remove(all_names ...string) {
	for _, name := range all_names {
		name = strings.ToUpper(name)
		delete(macros, name)
		delete(bare_macros, name)
	}
}

func CopyToMap() (copy map[string]string) {
	copy = make(map[string]string)
	maps.Copy(copy, macros)
	return copy
}

func AddKeyValPairs(key_val ...string) {
	for _, def := range key_val {
		split := strings.SplitN(def, "=", 2)
		var name, val string
		if len(split) >= 1 {
			name = split[0]
		}
		if name == "" {
			continue
		}
		if len(split) != 2 {
			set_bare(name)
			continue
		}
		val = split[1]
		Set(name, val)
	}
}

// Backup copies the macro table. The returned function restores it,
// including which macros were defined without a value
func Backup() (restore func()) {
	old_macros, old_bare := CopyToMap(), maps.Clone(bare_macros)
	return func() {
		macros, bare_macros = old_macros, old_bare
	}
}

// Mostly meant to be used for unit tests
func MakeFromMap(ref map[string]string) {
	macros = make(map[string]string)
	bare_macros = make(map[string]bool)
	maps.Copy(macros, ref)
}

func (item *MacroEnabled) Enabled() bool {
	if slices.ContainsFunc(item.Unless, IsSet) {
		// if verbose { fmt.Printf("Disabled because %s was set\n",disabler)}
		return false
	}
	if slices.ContainsFunc(item.When, IsSet) {
		// if verbose { fmt.Printf("Enabled because %s was set\n",enabler)}
		return true
	}
	return len(item.When) == 0
}

// check incompatible macro settings
func CheckMacros() error {
	if e := check_pxlclk(); e != nil {
		return e
	}
	if err := check_credits_pages(); err != nil {
		return err
	}
	if err := check_lever(); err != nil {
		return err
	}
	if IsSet("JTFRAME_PLL_TUNE") && Get("CORE_OSD") != "" {
		return fmt.Errorf("jtframe: JTFRAME_PLL_TUNE and CORE_OSD are incompatible because both use status bits 13:15")
	}
	// Check that MiST DIPs are defined after the
	// last used status bit
	dipbase, _ := strconv.Atoi(Get("JTFRAME_DIPBASE"))
	if target_uses_dipbase(Get("TARGET")) {
		if IsSet("JTFRAME_OSD_TEST") && dipbase < 11 {
			return fmt.Errorf("MiST DIP base is smaller than the required value by JTFRAME_OSD_TEST")
		}
	}
	if IsSet("JTFRAME_MR_LF_BRAM") && !IsSet("JTFRAME_VERTICAL") {
		return fmt.Errorf("jtframe: JTFRAME_MR_LF_BRAM requires JTFRAME_VERTICAL")
	}
	if IsSet("JTFRAME_MR_GAME_DDR") {
		for _, name := range []string{"JTFRAME_VERTICAL", "JTFRAME_LF_BUFFER", "JTFRAME_MR_DDRLOAD"} {
			if IsSet(name) {
				return fmt.Errorf("jtframe: JTFRAME_MR_GAME_DDR uses the DDR port that %s needs", name)
			}
		}
	}
	if IsSet("JTFRAME_JOY1_POS") && GetInt("JTFRAME_DIPBASE") < 20 {
		return fmt.Errorf("jtframe: JTFRAME_JOY1_POS requires JTFRAME_DIPBASE to be at least 20")
	}
	if IsSet("JTFRAME_SDRAM_XL") && IsSet("JTFRAME_SDRAM_LARGE") {
		return fmt.Errorf("jtframe: cannot define both JTFRAME_SDRAM_XL and JTFRAME_SDRAM_LARGE")
	}
	if IsSet("JTFRAME_SDRAM_XL") {
		for _, name := range []string{"JTFRAME_BA1_START", "JTFRAME_BA2_START", "JTFRAME_BA3_START"} {
			if IsSet(name) {
				return fmt.Errorf("jtframe: %s cannot be defined with JTFRAME_SDRAM_XL; use header.offset in mame2mra.toml", name)
			}
		}
	}
	// sim macros
	maxframe_str := Get("MAXFRAME")
	dumpstart_str := Get("DUMP_START")
	maxframe, _ := strconv.Atoi(maxframe_str)
	dumpstart, _ := strconv.Atoi(dumpstart_str)
	if dumpstart > maxframe {
		return fmt.Errorf("Set a frame start for dumping within the simulation range")
	}
	if IsSet("JTFRAME_HEADER") && !IsInt("JTFRAME_HEADER") {
		header := Get("JTFRAME_HEADER")
		return fmt.Errorf("Cannot parse JTFRAME_HEADER=%s\n", header)
	}
	if IsSet("JTFRAME_HEADER") && GetInt("JTFRAME_HEADER")%4 != 0 {
		return fmt.Errorf("jtframe: JTFRAME_HEADER must be a multiple of four for Analogue Pocket compatibility")
	}
	if header := GetInt("JTFRAME_HEADER"); IsSet("JTFRAME_HEADER") && (header < 8 || header > 256) {
		return fmt.Errorf("jtframe: JTFRAME_HEADER must be between 8 and 256. The last %d bytes are reserved for JTFRAME", HEADER_BLOCK)
	}
	if e := check_integer("JTFRAME_WIDTH", "JTFRAME_HEIGHT", "JTFRAME_LF_HW", "JTFRAME_LF_VW"); e != nil {
		return e
	}
	return nil
}

// JTFRAME_LEVER must name one of the core buttons, counting from 1
func check_lever() error {
	if !IsSet("JTFRAME_LEVER") {
		return nil
	}
	if IsBare("JTFRAME_LEVER") {
		return fmt.Errorf("jtframe: JTFRAME_LEVER needs the button number, e.g. JTFRAME_LEVER=3")
	}
	if !IsInt("JTFRAME_LEVER") {
		return fmt.Errorf("jtframe: JTFRAME_LEVER must be a button number")
	}
	lever, buttons := GetInt("JTFRAME_LEVER"), GetInt("JTFRAME_BUTTONS")
	if lever < 1 || lever > buttons {
		return fmt.Errorf("jtframe: JTFRAME_LEVER=%d is not between 1 and JTFRAME_BUTTONS=%d", lever, buttons)
	}
	return nil
}

func check_credits_pages() error {
	if !IsSet("JTFRAME_CREDITS_PAGES") {
		return nil
	}
	if !IsInt("JTFRAME_CREDITS_PAGES") {
		return fmt.Errorf("jtframe: JTFRAME_CREDITS_PAGES must be an integer")
	}
	pages := GetInt("JTFRAME_CREDITS_PAGES")
	if pages < 1 || pages > 16 {
		return fmt.Errorf("jtframe: JTFRAME_CREDITS_PAGES must be between 1 and 16 (got %d)", pages)
	}
	return nil
}
