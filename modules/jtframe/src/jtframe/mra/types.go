/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	. "jotego/jtframe/xmlnode"
	"path/filepath"
	"slices"
	"strings"
)

var Verbose bool

type Args struct {
	Core                string
	Toml_path, Xml_path string
	outdir, altdir      string
	cheatdir, pocketdir string
	Info                []Info
	Buttons             string
	Year, Setname       string
	SkipMRA, SkipPocket bool
	GeneratePatches     bool
	SkipROM, Md5        bool // By skipping the ROM generation,
	// the md5 will be set to None, unless Md5 is true
	Show_platform        bool
	MainOnly, PrintNames bool
	JTbin                bool // copy to JTbin & disable debug features
	Nodbg                bool // do not parse games in the debug section
	URL, Rom_path        string
	// private
	firmware_dir     string
	cur_alt_version  string
	mra_cfg          Mame2MRA
	main_copied      bool
	stale_patch_mras map[string]bool
	// restore the macros of each target
	mra_macros, pocket_macros func()
}

// MRA files are built with the MiSTer macros, Pocket files with the Pocket ones
const (
	mra_target    = "mister"
	pocket_target = "pocket"
)

type Selectable struct {
	Machine, Setname   string
	Machines, Setnames []string
}

type Matchable interface {
	Match(x *MachineXML) int
}

type Matcher interface {
	IsMatch(m Matchable) bool
}

// find if a selectable object is a match for a machine
// use bestMatch below for slices
func (this Selectable) Match(x *MachineXML) int {
	if this.Setname == x.Name || (this.Machine == x.Name && x.Cloneof == "") {
		return 3
	}
	if slices.Contains(this.Setnames, x.Name) {
		return 3
	}
	if this.Machine == x.Cloneof && x.Cloneof != "" {
		return 2
	}
	for _, each := range this.Machines {
		if each == x.Cloneof {
			return 2
		}
		if each == x.Name && x.Cloneof == "" {
			return 3
		}
	}
	if this.Machine == "" && this.Setname == "" && len(this.Machines) == 0 && len(this.Setnames) == 0 {
		return 1
	}
	return 0
}

// returns the index of the best match for a machine in a selectable slice
func bestMatch(size int, match func(k int) int) int {
	v := 0  // value
	i := -1 // index
	for k := range size {
		cur := match(k)
		if cur > v {
			v = cur
			i = k
		}
	}
	return i
}

func is_family(name string, machine *MachineXML) bool {
	return name != "" && (name == machine.Name || name == machine.Cloneof)
}

type RegCfg struct {
	Selectable
	Name, Rename,
	Start string // Matches a macro in macros.def that should be an integer value
	start         int // Private translation of the Start value
	Width, Len    int
	Rom_len       int
	Reverse, Skip bool
	// Mirror will duplicate the part entries until the region length is filled
	// instead of filling it with FF
	Mirror       bool
	Reverse_only []int // specify ROM widths to which the reverse will be applied
	No_offset    bool  // Using the default offset helps in some CPU configurations. If the file order is not changed,
	// keeping the original offset usually has no effect as the offset is just the file size
	// when reverse=true or a sort/sequence changes the file order, the offset may introduce
	// warning messages or fillers, so no_offset=true is needed
	Sort_even bool // sort ROMs by pushing all even ones first, and then the odd ones
	Singleton bool // Each file can only merge with itself to make interleave sections
	// The upper and lower halves of the same file are merged together
	Sequence []int // File sequence, where the first file is identified with a 0, the next with 1 and so on
	// ROM files can be repeated or omitted in the sequence
	Frac struct {
		// take n bytes from each part (1 part=1 file)
		// files=multiple of parts
		Bytes, Parts int
	}
	Overrules []struct { // Overrules the region settings for specific files
		Names   []string
		Reverse bool
	}
	Custom struct { // If there is not dump available, jtframe will try to make one
		// the assembly source code must be in cores/corename/firmware/machine.s or setname.s
		// Machine, Setname string // Optional filters
		Dev string // Device name for assembler
	}
	Parts []RegParts
	Files []MameROM // This replaces the information in mame.xml completely if present
}

type RegParts struct {
	Name, Crc, Map string
	Length, Offset int
}

func (this *RegCfg) EffName() string {
	if this.Rename != "" {
		return this.Rename
	}
	return this.Name
}

func (this *RegCfg) HasRegionPattern() bool {
	return strings.ContainsAny(this.EffName(), "?*")
}

func (this *RegCfg) MatchRegion(name string) bool {
	eff_name := this.EffName()
	if !this.HasRegionPattern() {
		return eff_name == name
	}
	matched, e := filepath.Match(eff_name, name)
	return e == nil && matched
}

type RawData struct {
	Data string
	Selectable
}

type HeaderCfg struct {
	Info      string
	Fill      int
	Data      []HeaderData
	Registers []HeaderReg
	PCBs      []Selectable
	// Offset in the ROM stream of each ROM region
	Offset HeaderOffset
	// Regions emitted right after the inline header bytes. They count as part of JTFRAME_HEADER
	// and are not part of the region stream
	Embed  []string
	Frames []FrameCfg // indicates that the game draws a black frame around the active video
	// Filled automatically
	len      int
	embedded int // bytes of embedded regions in this machine
	node     *XMLNode
}

type HeaderData struct {
	RawData
	Offset int
	Dev    string // required device name to apply these data, ignored if blank
	Pcb_id bool
}

type HeaderReg struct {
	Name   string
	Pos    string // format: byte[msb:lsb] or byte[bit]
	Desc   string
	Values []HeaderRegValue
	// private
	parts    []headerRegPart
	bitwidth int
}

type HeaderRegValue struct {
	Selectable
	Value int
}

type headerRegPart struct {
	// from header byte at offset take [msb:lsb]
	offset, msb, lsb int
	// and place it at bit [at]
	at   int
	mask int
}

type HeaderOffset struct {
	Bits     int
	Reverse  bool
	Start    int // Start location for the offset table
	Regions  []string
	Optional []string // Trailing generated regions; absent entries are FFFF
}

type rom_region_key struct {
	setname, altversion, region string
}

type Info struct {
	Tag, Value string
}

type Overrule_t struct {
	Selectable
	Rotate int
}

type DIPOffset struct {
	Selectable
	Name  string
	Value int
}

type FrameCfg struct {
	Selectable
	Width int
}

type GlobalCfg struct {
	Info             []Info
	Author           []string
	Webpage, Twitter string
	Platform         string // Used by the Pocket target
	Zip              struct {
		Alt string
	}
	Orientation struct {
		Fixed bool
	}
	Overrule []Overrule_t // overrules values in MAME XML
}

type Mame2MRA struct {
	Global GlobalCfg

	Pocket struct {
		Display_modes []int
	}

	Cheat struct {
		Disable bool
		Files   []struct {
			Selectable
			AsmFile string
			Skip    bool
		}
	}

	Parse ParseCfg

	Buttons struct {
		Core int
		Dial []struct {
			Selectable
			Raw, Reverse bool
		}
		Names []ButtonCfg
	}

	Dipsw DipswCfg
	rbf   string
	// Rbf struct {
	//  Name string
	//  Dev  []struct {
	//      Dev, Rbf string
	//  }
	//  Machines []struct {
	//      Machine, Setname, Rbf string
	//  }
	// }

	Header HeaderCfg
	Video  struct {
		Interleaved_MRAs *Selectable // Games receiving an additional interlaced-video MRA
	}
	Audio struct {
		Volume []VolumeCfg
	}
	ROM struct {
		Firmware string // Used for consoles by the Pocket target
		Regions  []RegCfg
		Order    []string
		Carts    []string
		Remove   []string // Remove specific files from the dump
		// Splits break a file into chunks using the offset and length MRA attributes
		// Offset sets the break point, and Min_len the minimum length for each chunk
		// This can be used to group several files in a different order (see Golden Axe)
		// or to make a file look bigger than it is (see Bad Dudes)
		Splits []struct {
			Selectable
			Region          string
			Offset, Min_len int
		}
		Blanks []struct {
			Selectable
			Region      string
			Offset, Len int
		}
		Patches       []ROMPatch
		Patch_sources []patchSource
		region_data   map[rom_region_key][]byte
		Nvram         struct {
			Selectable
			length   int        // set internally
			Defaults []RawData  // Initial value for NVRAM
			Patches  []struct { // Changes applied on top of the default
				Selectable
				Offset int
				Data   string
			}
		}
	}
}

type VolumeCfg struct {
	Selectable
	Value int
}

type DipswCfg struct {
	Delete   []DIPswDelete
	Offset   []DIPOffset
	base     int // Define it macros.def as JTFRAME_DIPBASE
	Bitcnt   int // Total bit count (including all switches)
	Defaults []struct {
		Selectable
		Value string // bytes in hex, comma separated, bits 7-0 first
	}
	Extra  []DipswExtra
	Rename []DipswCfgRename
}

type DipswExtra struct {
	Selectable
	Name, Options, Bits, Target string // a blank target applies to all
}

func (extra DipswExtra) for_target(target string) bool {
	return extra.Target == "" || extra.Target == target
}

type DIPswDelete struct {
	Selectable
	Names []string
}

type DipswCfgRename struct {
	Name, To string   // Will make Name <- To
	Values   []string // Will rename the values if present
}

type ParsedMachine struct {
	machine     *MachineXML
	mra_xml     *XMLNode
	cloneof     bool
	def_dipsw   string
	coremod     int
	err         error
	rom_regions []string // Original MAME region names, before TOML renaming.
}

// Configure whether to parse or not a machine
type ParseCfg struct {
	All           bool // parse all games
	Sourcefile    []string
	Machine       MachineXML // Explicit Machine
	Main_setnames []string   // setname to be used as the main ones to copy in mister/releases
	Rename        []struct {
		Setname string
		Name    string
	}
	Older int // minimum year allow to parse
	Skip  struct {
		Selectable
		Descriptions []string
		Bootlegs     bool
	}
	Debug struct { // the games here will not be parsed if JTFRAME_RELEASE is set
		Selectable
	}
	Mustbe struct { // If any of these conditions are met, the game will be parsed
		// empty arrays or strings are not used for comparison
		// Descriptions []string
		// Setnames     []string
		Machines []string
		Devices  []string // list of devices the game must contain to be parsed
	}
	Parents []struct {
		Name, Description string
	}
}
