/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mem

import (
	"fmt"
	"regexp"
	"strconv"
	"strings"

	"jotego/jtframe/macros"
)

type Args struct {
	Core    string
	Target  string
	Verbose bool
	Local   bool // Dump to local folder, else dump to target folder
	Nodbg   bool
	// The memory selection (SDRAM, DDR, BRAM...) will be here
}

type path_finder interface {
	get_path(fname string, prefix bool) string
}

type Bus interface {
	Get_dw() int
	Get_aw() int
	Get_dname() string
	Is_wr() bool
	Is_nbits(n int) bool
}

type BRAMBus struct {
	macros.MacroEnabled `yaml:",inline"`

	Name       string        `yaml:"name"`
	Size       any           `yaml:"size"`
	Addr_width int           `yaml:"addr_width"` // Width for counting all *bytes*
	Data_width int           `yaml:"data_width"`
	Rw         bool          `yaml:"rw"`
	We         string        `yaml:"we"`
	Latch      string        `yaml:"latch"`
	Addr       string        `yaml:"addr"`
	Din        string        `yaml:"din"`  // optional name for din signal
	Dout       string        `yaml:"dout"` // optional name for dout signal
	Simfile    BRAMSimfile   `yaml:"simfile"`
	Prom       bool          `yaml:"prom"` // program contents after JTFRAME_PROM_START
	Ioctl      BRAMBus_Ioctl `yaml:"ioctl"`
	Dual_port  BRAMDualPort  `yaml:"dual_port"`
	ROM        struct {      // Use the BRAM as ROM
		Offset string `yaml:"offset"`
	} `yaml:"rom"`
	// Derived information
	PROM_offset int `yaml:"-"` // PROM offset in .rom file
}

type BRAMDualPort struct {
	Name  string `yaml:"name"`
	Addr  string `yaml:"addr"` // may be needed if the RAM is 8 bits, but the dual port comes from a 16-bit address bus, so [...:1] should be added
	Din   string `yaml:"din"`  // optional name for din signal
	Dout  string `yaml:"dout"` // optional name for dout signal
	Rw    bool   `yaml:"rw"`
	We    string `yaml:"we"`
	Latch string `yaml:"latch"`
	// filled later
	AddrFull string `yaml:"-"` // contains the bus indexes
}

var size_re = regexp.MustCompile(`^(\d+)(?:\s*(B|k|kB|M|MB))?$`)

// ParseSize converts a size in bytes, with an optional B, k, kB, M or MB
// suffix, to bytes
func ParseSize(size_text string) (int, error) {
	size_text = strings.TrimSpace(size_text)
	if size_text == "" {
		return 0, fmt.Errorf("size cannot be empty")
	}
	parts := size_re.FindStringSubmatch(size_text)
	if parts == nil {
		return 0, fmt.Errorf("size must be an integer number of bytes, or use the exact suffixes B, k, kB, M or MB")
	}
	size_value, err := strconv.Atoi(parts[1])
	if err != nil {
		return 0, fmt.Errorf("size must be an integer number of bytes, or use the exact suffixes B, k, kB, M or MB")
	}
	if size_value <= 0 {
		return 0, fmt.Errorf("size must be greater than zero")
	}
	multiplier := 1
	switch parts[2] {
	case "k", "kB":
		multiplier = 1024
	case "M", "MB":
		multiplier = 1024 * 1024
	}
	return size_value * multiplier, nil
}

type BRAMBus_Ioctl struct {
	macros.MacroEnabled `yaml:",inline"`
	Save                bool `yaml:"save"`
	Order               int  `yaml:"order"`
	Restore             bool `yaml:"restore"`
}

type DownloadCfg struct {
	Pre_addr  bool     `yaml:"pre_addr"`  // Pass some signals to the game so it can remap the download address
	Post_addr bool     `yaml:"post_addr"` // Pass some signals to the game so it can remap the download address
	Post_data bool     `yaml:"post_data"` // Pass some signals to the game so it can remap the download data
	Prom      []string `yaml:"prom"`      // MAME regions delivered through prom_we
}

// SDRAM bus key "region": MAME region loaded in the bus' bank and offset.
// Scalar form: region: name. Map form: region: { name: gfx, interleave: 8MB }
type BusRegion struct {
	Name             string `yaml:"-"`
	Interleave       string `yaml:"-"` // as written in the YAML file
	Interleave_bytes int    `yaml:"-"` // 0 if there is no interleave
}

func (r BusRegion) Defined() bool { return r.Name != "" }

type Include struct {
	Core string `yaml:"core"` // if not null, it will load from that game cfg folder
	File string `yaml:"file"` // if null, mem.yaml will be used
}

type Param struct {
	Name  string `yaml:"name"`
	Value string `yaml:"value"` // if null, the value will be a macro of the same name
	// use "..." if the value starts by ` because of a macro calling
}

type Port struct {
	Name  string `yaml:"name"`
	MSB   int    `yaml:"msb"`
	LSB   int    `yaml:"lsb"`
	Input bool   `yaml:"input"`
}

type ClockCfg struct {
	Div     int      `yaml:"div"` // with mul, freq is not used
	Mul     int      `yaml:"mul"` // freq can only be combined with mul=1
	Freq    string   `yaml:"freq"`
	Outputs []string `yaml:"outputs"`
	Gate    []string `yaml:"gate"` // SDRAM buses that will halt the clock enable
	// values for jtframe_frac_cen instantiation
	ClkName string `yaml:"-"`
	KHz     int    `yaml:"-"` // clock frequency in kHz
	WC      int    `yaml:"-"`
	W       int    `yaml:"-"`
	OutStr  string `yaml:"-"`
	Comment string `yaml:"-"`
	Busy    string `yaml:"-"`
	// private
	ratio float64
	freq  float64
}

type IoctlBus struct { // not a YAML type
	DW, AW, AWl                      int
	Blocks, SkipBlocks, Size, SizekB int
	Name, Dout, A, Amx, Din, We      string
}

type Ioctl struct {
	Dump    bool
	DinName string
	SkipAll int
	Buses   [8]IoctlBus
}

type AudioRC struct {
	R string `yaml:"r"`
	C string `yaml:"c"`
}

type AudioSallenKey struct {
	R1 string `yaml:"R1"`
	R2 string `yaml:"R2"`
	R3 string `yaml:"R3"`
	C1 string `yaml:"C1"`
	C2 string `yaml:"C2"`
}

type AudioCh struct {
	Name      string          `yaml:"name"`
	Module    string          `yaml:"module"`
	Rsum      string          `yaml:"rsum"`
	Rout      string          `yaml:"-"`   // output impedance, from the module
	Pre       string          `yaml:"pre"` // pre-amplifier gain
	Vpp       string          `yaml:"vpp"` // peak-to-peak voltage range, 1.0=>5V
	Highpass  *AudioRC        `yaml:"highpass"`
	HPole     string          `yaml:"-"`
	RC        []AudioRC       `yaml:"rc"`
	Fir       string          `yaml:"fir"` // CSV file containing filter coefficients
	SallenKey *AudioSallenKey `yaml:"sallen-key"`
	DCrm      bool            `yaml:"dcrm"`
	// Stereo, Unsigned and Data_width are filled from Module, if the Module is present
	Stereo     bool `yaml:"stereo"`
	Unsigned   bool `yaml:"unsigned"`
	Data_width int  `yaml:"data_width"`
	Rc_en      bool `yaml:"rc_en"` // the game module can switch the RC filters
	// Derived from RC information
	Firhex  string `yaml:"-"` // name for file with FIR filter coefficients in hexadecimal
	Filters int    `yaml:"-"` // number of RC filters (each one is made of two poles)
	Pole    string `yaml:"-"`
	Fcut    [2]int `yaml:"-"`
	Gain    string `yaml:"-"`
	gain    float64
	rout    float64
}

// AudioModule holds the properties of a sound module in audio_mod.yaml
type AudioModule struct {
	Data_width int    `yaml:"data_width"`
	SumBits    int    `yaml:"sum_bits"`
	Unsigned   bool   `yaml:"unsigned"`
	Stereo     bool   `yaml:"stereo"`
	DCrm       bool   `yaml:"dcrm"`
	Vpp        string `yaml:"vpp"`
	Rout       string `yaml:"rout"` // output impedance
}

type audioGain float64

func (g *audioGain) UnmarshalYAML(unmarshal func(any) error) error {
	if err := unmarshal((*float64)(g)); err != nil {
		return err
	}
	if !(*g > 0) {
		return fmt.Errorf("audio gain must be positive when specified")
	}
	return nil
}

type AudioPCB struct {
	Rfb   string    `yaml:"rfb"`   // feedback resistor of final opamp
	Rsums []string  `yaml:"rsums"` // summing resistor for each channel
	Pres  []float64 `yaml:"pres"`  // pre-gains
	Gain  audioGain `yaml:"gain"`  // multiplies audio.gain for this PCB
	// Derived, not in YAML
	Gaincfg string `yaml:"-"`
}

type Audio struct {
	Mute              bool      `yaml:"mute"`
	RC                AudioRC   `yaml:"rc"`
	Rsum              string    `yaml:"rsum"`
	Rsum_feedback_res bool      `yaml:"rsum_feedback_res"`
	Gain              audioGain `yaml:"gain"` // additional global gain
	Channels          []AudioCh `yaml:"channels"`
	// Fractional divider information to generate 192kHz clock
	FracW      int        `yaml:"-"`
	FracN      int        `yaml:"-"`
	FracM      int        `yaml:"-"`
	PCB        []AudioPCB `yaml:"pcb"`
	PCB_offset int        `yaml:"pcb_offset"` // header byte with the PCB index
	// Derived information
	Boost      bool   `yaml:"-"`
	GlobalPole string `yaml:"-"`
	GlobalFcut int    `yaml:"-"`
	Stereo     bool   `yaml:"-"`
}

type MemConfig struct {
	Include  []Include   `yaml:"include"`
	Download DownloadCfg `yaml:"download"`
	SDRAM    SDRAMCfg    `yaml:"sdram"`
	BRAM     []BRAMBus   `yaml:"bram"`
	Params   []Param     `yaml:"params"`
	Ports    []Port      `yaml:"ports"`
	Game     string      `yaml:"game"` // optional: Overrides using Core as the jt<core>_game module
	Audio    Audio       `yaml:"audio"`
	// There will be other memory models supported here
	// Like DDR, BRAM, etc.
	// This part does not go in the YAML file
	// But is acquired from the .def or the Args
	Core    string `yaml:"-"`
	verbose bool
	Clocks  map[string][]ClockCfg `yaml:"clocks"`
	// Precalculated values
	Unused [4]bool `yaml:"-"` // true for unused banks
	// Derived information
	Ioctl          Ioctl     `yaml:"-"`
	Gfx4           string    `yaml:"-"`
	Gfx8           string    `yaml:"-"`
	Gfx16          string    `yaml:"-"`
	Gfx16b         string    `yaml:"-"`
	Gfx16c         string    `yaml:"-"`
	Gfx8b0         int       `yaml:"-"`
	Gfx16b0        int       `yaml:"-"`
	Balut          int       `yaml:"-"`
	Lutsh          int       `yaml:"-"`
	BalutEntries   int       `yaml:"-"`
	BalutReverse   bool      `yaml:"-"`
	Region_map     RegionMap `yaml:"-"` // destinations of the header table regions
	header_regions []string  // [header] offset.regions in mame2mra.toml
}

type SDRAMCfg struct {
	Banks       []SDRAMBank      `yaml:"banks"`
	Burst       string           `yaml:"burst"`
	Big_endian  bool             `yaml:"big_endian"`
	Cache_lanes []SDRAMCacheLine `yaml:"cache-lanes"`
	Tag_ram     bool             `yaml:"-"`
}

type SDRAMBank struct {
	Buses []SDRAMBus `yaml:"buses"`
	// Precalculated values
	MemType string `yaml:"-"`
}

type SDRAMBus struct {
	macros.MacroEnabled `yaml:",inline"`

	Name        string `yaml:"name"`
	Offset      string `yaml:"offset"`
	Latch       string `yaml:"latch"`
	Addr        string `yaml:"addr"`
	Addr_width  int    `yaml:"addr_width"` // Width for counting all *bytes*
	Data_width  int    `yaml:"data_width"`
	Cache_size  any    `yaml:"cache_size"`
	Cache_large bool   `yaml:"-"`
	// Transform exposes the large cache's line-fill address as <name>_pre_addr and
	// takes the SDRAM address back on <name>_post_addr, so the core can apply an
	// address scrambler between the cache and the SDRAM (same concept as the
	// download's post_addr). Requires a string cache_size (large cache).
	Transform  bool         `yaml:"transform"`
	Rw         bool         `yaml:"rw"`
	Dont_erase bool         `yaml:"do_not_erase"`
	Dsn        string       `yaml:"dsn"` // optional name for dsn signal
	Din        string       `yaml:"din"` // optional name for din signal
	Cs         string       `yaml:"cs"`
	Gfx        string       `yaml:"gfx_sort"`
	Gfx_en     string       `yaml:"gfx_sort_en"`
	Simfile    SDRAMSimfile `yaml:"simfile"`
	Region     BusRegion    `yaml:"region"` // MAME region loaded at this bus' bank and offset
}

type SDRAMCacheLine struct {
	macros.MacroEnabled `yaml:",inline"`
	Name                string          `yaml:"name"`
	Data_width          int             `yaml:"data_width"`
	Blocks              SDRAMCacheCfg   `yaml:"blocks"`
	At                  SDRAMCacheAddr  `yaml:"at"`
	Rw                  bool            `yaml:"rw"`
	Flush               SDRAMCacheFlush `yaml:"flush"`
	Simfile             SDRAMSimfile    `yaml:"simfile"`
	Total               int             `yaml:"-"`
	Span_bytes          int             `yaml:"-"`
	Full_range          bool            `yaml:"-"`
}

type SDRAMCacheFlush struct {
	Enable      bool     `yaml:"enable"`
	Invalidates []string `yaml:"invalidates"`
}

type SDRAMCacheCfg struct {
	Count      int    `yaml:"count"`
	Size       string `yaml:"size"`
	Size_bytes int    `yaml:"-"`
}

type BRAMSimfile struct {
	Enabled    bool `yaml:"-"`
	Big_endian bool `yaml:"big_endian"`
}

type SDRAMSimfile struct {
	Name       string `yaml:"name"`
	Big_endian bool   `yaml:"big_endian"`
}

type SDRAMCacheAddr struct {
	Bank         int    `yaml:"bank"`
	Chip         int    `yaml:"chip"`
	Offset       string `yaml:"offset"`
	Length       string `yaml:"length"`
	Length_bytes int    `yaml:"-"`
	Defined      bool   `yaml:"-"`
}

// The YAML decoder rejects unknown keys (see common.UnmarshalYAML). The
// methods below only add checks or derived values: each one decodes into a
// type without methods to reuse the default decoding

func (line *SDRAMCacheLine) UnmarshalYAML(unmarshal func(any) error) error {
	type cache_line SDRAMCacheLine
	if e := unmarshal((*cache_line)(line)); e != nil {
		return e
	}
	if line.Name == "" {
		return fmt.Errorf("cache line entries must a name")
	}
	return nil
}

// starts from the current values so that a download section merges with
// the one of an included file, as yaml does for plain structs
func (dl *DownloadCfg) UnmarshalYAML(unmarshal func(any) error) error {
	type download DownloadCfg
	if e := unmarshal((*download)(dl)); e != nil {
		return e
	}
	for _, name := range dl.Prom {
		if strings.TrimSpace(name) == "" {
			return fmt.Errorf("download.prom region names cannot be empty")
		}
	}
	return nil
}

func (r *BusRegion) UnmarshalYAML(unmarshal func(any) error) (err error) {
	var name string
	if unmarshal(&name) == nil {
		if strings.TrimSpace(name) == "" {
			return fmt.Errorf("region name cannot be empty")
		}
		r.Name = name
		return nil
	}
	type bus_region struct {
		Name       string `yaml:"name"`
		Interleave any    `yaml:"interleave"`
	}
	var aux bus_region
	if e := unmarshal(&aux); e != nil {
		return fmt.Errorf("region must be a name or a map with name and interleave: %w", e)
	}
	if strings.TrimSpace(aux.Name) == "" {
		return fmt.Errorf("region name cannot be empty")
	}
	r.Name = aux.Name
	if aux.Interleave != nil {
		r.Interleave = fmt.Sprint(aux.Interleave)
		r.Interleave_bytes, err = ParseSize(r.Interleave)
		if err != nil {
			return fmt.Errorf("region interleave: %w", err)
		}
	}
	return nil
}

func (sim *BRAMSimfile) UnmarshalYAML(unmarshal func(any) error) error {
	type bram_simfile BRAMSimfile
	if e := unmarshal((*bram_simfile)(sim)); e != nil {
		return e
	}
	sim.Enabled = true
	return nil
}

// size is kept as written for numbers too: fmt.Sprint(4096) and not 0x1000
func (cfg *SDRAMCacheCfg) UnmarshalYAML(unmarshal func(any) error) error {
	type cache_blocks_select struct {
		macros.MacroEnabled `yaml:",inline"`
		Count               int `yaml:"count"`
		Size                any `yaml:"size"`
	}
	type cache_blocks struct {
		Count  int                   `yaml:"count"`
		Size   any                   `yaml:"size"`
		Select []cache_blocks_select `yaml:"select"`
	}
	var aux cache_blocks
	if e := unmarshal(&aux); e != nil {
		return e
	}
	cfg.Count = aux.Count
	if aux.Size != nil {
		cfg.Size = fmt.Sprint(aux.Size)
	}
	for _, each := range aux.Select {
		if !each.Enabled() {
			continue
		}
		if each.Count != 0 {
			cfg.Count = each.Count
		}
		if each.Size != nil && fmt.Sprint(each.Size) != "" {
			cfg.Size = fmt.Sprint(each.Size)
		}
	}
	return nil
}

func (addr *SDRAMCacheAddr) UnmarshalYAML(unmarshal func(any) error) error {
	type cache_line_at SDRAMCacheAddr
	if e := unmarshal((*cache_line_at)(addr)); e != nil {
		return e
	}
	addr.Defined = true
	return nil
}

type Optional interface {
	Enabled() bool
}
