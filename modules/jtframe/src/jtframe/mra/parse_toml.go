/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"fmt"
	"io"
	"os"
	"regexp"
	"slices"
	"strings"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"

	"github.com/BurntSushi/toml"
)

func ParseTomlFile(corename string) (mra_cfg Mame2MRA, e error) {
	toml_path := TomlPath(corename)
	toml_file, e := os.Open(toml_path)
	if e != nil {
		return Mame2MRA{}, e
	}
	defer toml_file.Close()
	return ParseToml(corename, toml_file)
}

func TomlPath(corename string) string {
	return common.CorePath(corename, "cfg", "mame2mra.toml")
}

func ParseToml(corename string, toml_file io.Reader) (mra_cfg Mame2MRA, e error) {
	if mra_cfg, e = NewMRAcfgFromTOML(toml_file); e != nil {
		return Mame2MRA{}, e
	}
	if len(mra_cfg.Global.Author) == 0 {
		mra_cfg.Global.Author = []string{"jotego"}
	}
	mra_cfg.apply_macros()
	if e = mra_cfg.prepare_regions(); e != nil {
		return Mame2MRA{}, fmt.Errorf("%w in core %s", e, corename)
	}
	if e = mra_cfg.validate_header_offset_order(); e != nil {
		return Mame2MRA{}, fmt.Errorf("%w in core %s", e, corename)
	}
	if e = mra_cfg.validate_optional_regions(); e != nil {
		return Mame2MRA{}, fmt.Errorf("%w in core %s", e, corename)
	}
	if e = mra_cfg.validate_header_embed(); e != nil {
		return Mame2MRA{}, fmt.Errorf("%w in core %s", e, corename)
	}
	if e = mra_cfg.validate_volume(); e != nil {
		return Mame2MRA{}, fmt.Errorf("%w in core %s", e, corename)
	}
	if e = mra_cfg.Header.validate_registers(); e != nil {
		return Mame2MRA{}, fmt.Errorf("%w in core %s", e, corename)
	}
	return mra_cfg, nil
}

func NewMRAcfgFromTOML(toml_file io.Reader) (mra_cfg Mame2MRA, e error) {
	e = decode_toml(toml_file, &mra_cfg)
	if e != nil {
		return mra_cfg, fmt.Errorf("problem while parsing TOML file: %w", e)
	}
	if e = mra_cfg.expand_sparse_patches(); e != nil {
		return mra_cfg, e
	}
	return mra_cfg, mra_cfg.validate_button_maps()
}

// decode_toml rejects keys that do not match a field of target.
// Keys match field names regardless of case
func decode_toml(source io.Reader, target any) error {
	text, e := io.ReadAll(source)
	if e != nil {
		return e
	}
	meta, e := toml.Decode(string(text), target)
	if e != nil {
		return e
	}
	undecoded := meta.Undecoded()
	if len(undecoded) == 0 {
		return nil
	}
	key := undecoded[0]
	name := key[len(key)-1]
	return fmt.Errorf("line %d: unknown field \"%s\" (%s)", find_toml_key_line(string(text), name), name, key)
}

// find_toml_key_line returns the first line outside comments that defines
// name, or 0. The key path in the error identifies the field when the same
// name appears earlier in another table
func find_toml_key_line(text, name string) int {
	quoted := regexp.QuoteMeta(name)
	definition := regexp.MustCompile(`(^|[\s{,.\[])("` + quoted + `"|'` + quoted + `'|` + quoted + `)\s*(=|\.|\])`)
	for k, line := range strings.Split(text, "\n") {
		if code, _, _ := strings.Cut(line, "#"); definition.MatchString(code) {
			return k + 1
		}
	}
	return 0
}

func (mra_cfg *Mame2MRA) apply_macros() {
	mra_cfg.Dipsw.base = macros.GetInt("JTFRAME_DIPBASE")
	// Set the number of buttons to the definition in the macros.def
	if mra_cfg.Buttons.Core == 0 {
		mra_cfg.Buttons.Core = macros.GetInt("JTFRAME_BUTTONS")
	}

	mra_cfg.Header.len = macros.GetInt("JTFRAME_HEADER")
	if len(mra_cfg.Dipsw.Delete) == 0 {
		mra_cfg.Dipsw.Delete = []DIPswDelete{
			{Names: []string{"Unused", "Unknown"}},
		}
	}
	// Add the NVRAM section if it was in the .def file
	if macros.Get("JTFRAME_IOCTL_RD") != "" {
		aux := macros.GetInt("JTFRAME_IOCTL_RD")
		mra_cfg.ROM.Nvram.length = int(aux)
	}
}

// For each ROM region, set the no_offset flag if a
// sorting option was selected
// And translate the Start macro to the private start integer value
func (mra_cfg *Mame2MRA) report_regions() {
	for _, this := range mra_cfg.ROM.Regions {
		if this.Start == "" {
			continue
		}
		fmt.Printf("Start in .ROM set to %X for region %s", this.start, this.Name)
		if this.Rename != "" {
			fmt.Printf(" (%s)", this.Rename)
		}
		fmt.Println()
	}
}

func (mra_cfg *Mame2MRA) prepare_regions() error {
	for k := 0; k < len(mra_cfg.ROM.Regions); k++ {
		this := &mra_cfg.ROM.Regions[k]
		if this.Start != "" {
			if !macros.IsInt(this.Start) {
				return fmt.Errorf("ROM region %s uses macro %s, but it is not defined or it is not an integer",
					this.Name, this.Start)
			}
			this.start = macros.GetInt(this.Start)
		}
		if this.Sort_even ||
			this.Singleton ||
			len(this.Sequence) > 0 {
			this.No_offset = true
		}
	}
	return nil
}
func (mra_cfg *Mame2MRA) validate_header_embed() error {
	if len(mra_cfg.Header.Embed) == 0 {
		return nil
	}
	if mra_cfg.Header.len == 0 {
		return fmt.Errorf("header.embed needs JTFRAME_HEADER to be defined")
	}
	for _, region := range mra_cfg.Header.Embed {
		if slices.Contains(mra_cfg.ROM.Order, region) {
			return fmt.Errorf("header.embed region %s must not be in rom.order", region)
		}
		if slices.Contains(mra_cfg.Header.Offset.Regions, region) {
			return fmt.Errorf("header.embed region %s cannot be in header.offset", region)
		}
	}
	return nil
}

func (mra_cfg *Mame2MRA) validate_header_offset_order() error {
	if len(mra_cfg.Header.Offset.Regions) == 0 || len(mra_cfg.ROM.Order) == 0 {
		return nil
	}
	last := -1
	for _, region := range mra_cfg.Header.Offset.Regions {
		pos := -1
		for k, ordered := range mra_cfg.ROM.Order {
			if ordered == region {
				pos = k
				break
			}
		}
		if pos < 0 {
			return fmt.Errorf("header.offset region %s is not present in rom.order", region)
		}
		if pos < last {
			return fmt.Errorf("header.offset region %s appears before a previous offset region in rom.order", region)
		}
		last = pos
	}
	return nil
}

func (cfg *Mame2MRA) validate_optional_regions() error {
	offset := cfg.Header.Offset
	if len(offset.Optional) == 0 {
		return nil
	}
	if cfg.Header.len == 0 {
		return fmt.Errorf("header.offset.optional needs JTFRAME_HEADER to be defined")
	}
	first_offset := len(offset.Regions) - len(offset.Optional)
	if first_offset < 0 || !slices.Equal(offset.Regions[first_offset:], offset.Optional) {
		return fmt.Errorf("header.offset.optional must list the final offset regions in order")
	}
	first_order := len(cfg.ROM.Order) - len(offset.Optional)
	if first_order < 0 || !slices.Equal(cfg.ROM.Order[first_order:], offset.Optional) {
		return fmt.Errorf("header.offset.optional must list the final rom.order regions in order")
	}
	if offset.Bits < 0 || offset.Bits >= 27 {
		return fmt.Errorf("header.offset.optional needs offset.bits in 0..26 for a 27-bit download")
	}
	for k, name := range offset.Optional {
		if name == "" || strings.ContainsAny(name, "?*") || slices.Index(offset.Regions, name) != first_offset+k {
			return fmt.Errorf("invalid optional ROM region %q", name)
		}
	}
	return nil
}
