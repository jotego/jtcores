/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mem

import (
	"fmt"
	"regexp"
	"strconv"
	"strings"

	"jotego/jtframe/common"
)

var Verbose bool

type Args struct {
	Core     string
	Target   string
	Verbose  bool
	Local    bool // Dump to local folder, else dump to target folder
	Make_inc bool
	Nodbg    bool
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
	// MacroEnabled
	When   []string `yaml:"when"`
	Unless []string `yaml:"unless"`

	Name       string        `yaml:"name"`
	Size       interface{}   `yaml:"size"`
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
	Dual_port  struct {
		Name string `yaml:"name"`
		Addr string `yaml:"addr"` // may be needed if the RAM is 8 bits, but the dual port comes from a 16-bit address bus, so [...:1] should be added
		Din  string `yaml:"din"`  // optional name for din signal
		Dout string `yaml:"dout"` // optional name for dout signal
		Rw   bool   `yaml:"rw"`
		We   string `yaml:"we"`
		Latch string `yaml:"latch"`
		// filled later
		AddrFull string // contains the bus indexes
	} `yaml:"dual_port"`
	ROM struct { // Use the BRAM as ROM
		Offset string `yaml:"offset"`
	} `yaml:"rom"`
	// Derived information
	PROM_offset int // PROM offset in .rom file
}

func parse_memory_size(size_text string) (int, error) {
	size_text = strings.TrimSpace(size_text)
	if size_text == "" {
		return 0, fmt.Errorf("size cannot be empty")
	}
	parts := regexp.MustCompile(`^(\d+)(?:\s*(B|k|kB|M|MB))?$`).FindStringSubmatch(size_text)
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
	// Instantiating MacroEnabled anonymously does not work
	// with the YAML package, so When and Unless are duplicated here
	When    []string `yaml:"when"`
	Unless  []string `yaml:"unless"`
	Save    bool     `yaml:"save"`
	Order   int      `yaml:"order"`
	Restore bool     `yaml:"restore"`
}

type DownloadCfg struct {
	Pre_addr  bool `yaml:"pre_addr"`  // Pass some signals to the game so it can remap the download address
	Post_addr bool `yaml:"post_addr"` // Pass some signals to the game so it can remap the download address
	Post_data bool `yaml:"post_data"` // Pass some signals to the game so it can remap the download data
	Noswab    bool `yaml:"noswab"`    // SWAB parameter of jtframe_download
	Prom      []string `yaml:"prom"` // MAME regions delivered through prom_we
}

// SDRAM bus key "region": MAME region loaded in the bus' bank and offset.
// Scalar form: region: name. Map form: region: { name: gfx, interleave: 8MB }
type BusRegion struct {
	Name             string
	Interleave       string // as written in the YAML file
	Interleave_bytes int    // 0 if there is no interleave
}

func (r BusRegion) Defined() bool { return r.Name!="" }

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
	Div     int      `yaml:"div"` // only div or freq may be used
	Mul     int      `yaml:"mul"` // defaults to 1 if missing
	Freq    string   `yaml:"freq"`
	Outputs []string `yaml:"outputs"`
	Gate    []string `yaml:"gate"` // SDRAM buses that will halt the clock enable
	// values for jtframe_frac_cen instantiation
	ClkName string
	KHz     int // clock frequency in kHz
	WC, W   int
	OutStr  string
	Comment string
	Busy    string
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
	Name   string    `yaml:"name"`
	Module string    `yaml:"module"`
	Rsum   string    `yaml:"rsum"`
	Rout   string    `yaml:"rout"` // output impedance
	Pre    string    `yaml:"pre"`  // pre-amplifier gain
	Vpp    string    `yaml:"vpp`   // peak-to-peak voltage range, 1.0=>5V
	RC     []AudioRC `yaml:"rc"`
	Fir    string    `yaml:"fir"` // CSV file containing filter coefficients
	SallenKey *AudioSallenKey `yaml:"sallen-key"`
	DCrm   bool      `yaml:"dcrm"`
	// These two are filled from Module, if the Module is present
	Stereo     bool `yaml:"stereo"`
	Unsigned   bool `yaml:"unsigned"`
	Data_width int  `yaml:"data_width"`
	Rc_en      bool `yaml:"rc_en"`
	// Derived from RC information
	Firhex  string // name for file with FIR filter coefficients in hexadecimal
	Filters int    // number of RC filters (each one is made of two poles)
	Pole    string
	rcen    string
	Fcut    [2]int
	Gain    string
	gain    float64
	rout    float64
}

type AudioPCB struct {
	Machine  string    `yaml:"machine"`
	Machines string    `yaml:"machines"`
	Rfb      string    `yaml:"rfb"`   // feedback resistor of final opamp
	Rsums    []string  `yaml:"rsums"` // summing resistor for each channel
	Pres     []float64 `yaml:"pres"`  // pre-gains
	Gain     float64   `yaml:"gain"`  // multiplies audio.gain for this PCB
	// Derived, not in YAML
	Gaincfg string
}

type Audio struct {
	Mute              bool      `yaml:"mute"`
	RC                AudioRC   `yaml:"rc"`
	Rsum              string    `yaml:"rsum"`
	Rsum_feedback_res bool      `yaml:"rsum_feedback_res"`
	Gain              float64   `yaml:"gain"` // additional global gain
	Channels          []AudioCh `yaml:"channels"`
	// Fractional divider information to generate 192kHz clock
	FracW, FracN, FracM int
	PCB                 []AudioPCB `yaml:"pcb"`
	PCB_offset          int        `yaml:"pcb_offset"` // header byte with the PCB index
	// Derived information
	GlobalPole string
	GlobalFcut int
	Stereo     bool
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
	Core   string
	Macros map[string]string
	Clocks map[string][]ClockCfg `yaml:"clocks"`
	// Precalculated values
	Colormsb int
	Unused   [4]bool // true for unused banks
	// Derived information
	Ioctl                 Ioctl
	Gfx4                  string
	Gfx8                  string
	Gfx16, Gfx16b, Gfx16c string
	Gfx8b0, Gfx16b0       int
	Balut, Lutsh          int
	BalutEntries          int
	BalutReverse          bool
	Region_map            RegionMap // destinations of the header table regions
	header_regions        []string  // [header] offset.regions in mame2mra.toml
}

type SDRAMCfg struct {
	Banks       []SDRAMBank      `yaml:"banks"`
	Burst       string           `yaml:"burst"`
	Big_endian  bool             `yaml:"big_endian"`
	Cache_lanes []SDRAMCacheLine `yaml:"cache-lanes"`
	Burst_len   int
	Tag_ram     bool
}

type SDRAMBank struct {
	Buses []SDRAMBus `yaml:"buses"`
	// Precalculated values
	MemType string
}

type SDRAMBus struct {
	// MacroEnabled
	When   []string `yaml:"when"`
	Unless []string `yaml:"unless"`

	Name       string          `yaml:"name"`
	Offset     string          `yaml:"offset"`
	Latch      string          `yaml:"latch"`
	Addr       string          `yaml:"addr"`
	Addr_width int             `yaml:"addr_width"` // Width for counting all *bytes*
	Data_width int             `yaml:"data_width"`
	Cache_size interface{}     `yaml:"cache_size"`
	Cache_large bool
	// Transform exposes the large cache's line-fill address as <name>_pre_addr and
	// takes the SDRAM address back on <name>_post_addr, so the core can apply an
	// address scrambler between the cache and the SDRAM (same concept as the
	// download's post_addr). Requires a string cache_size (large cache).
	Transform  bool            `yaml:"transform"`
	Rw         bool            `yaml:"rw"`
	Dont_erase bool            `yaml:"do_not_erase"`
	Dsn        string          `yaml:"dsn"` // optional name for dsn signal
	Din        string          `yaml:"din"` // optional name for din signal
	Cs         string          `yaml:"cs"`
	Gfx        string          `yaml:"gfx_sort"`
	Gfx_en     string          `yaml:"gfx_sort_en"`
	Simfile    SDRAMBusSimfile `yaml:"simfile"`
	Region     BusRegion       `yaml:"region"` // MAME region loaded at this bus' bank and offset
}

type SDRAMCacheLine struct {
	When       []string          `yaml:"when"`
	Unless     []string          `yaml:"unless"`
	Name       string            `yaml:"name"`
	Data_width int               `yaml:"data_width"`
	Blocks     SDRAMCacheCfg     `yaml:"blocks"`
	At         SDRAMCacheAddr    `yaml:"at"`
	Rw         bool              `yaml:"rw"`
	Flush      SDRAMCacheFlush   `yaml:"flush"`
	Simfile    SDRAMCacheSimfile `yaml:"simfile"`
	Total      int
	Span_bytes int
	Full_range bool
}

type SDRAMCacheFlush struct {
	Enable      bool     `yaml:"enable"`
	Invalidates []string `yaml:"invalidates"`
}

type SDRAMCacheCfg struct {
	Count      int    `yaml:"count"`
	Size       string `yaml:"size"`
	Size_bytes int
}

type SDRAMCacheCfgSelect struct {
	When   []string `yaml:"when"`
	Unless []string `yaml:"unless"`
	Count  int      `yaml:"count"`
	Size   string   `yaml:"size"`
}

type BRAMSimfile struct {
	Enabled    bool
	Big_endian bool `yaml:"big_endian"`
}

type SDRAMBusSimfile struct {
	Name       string `yaml:"name"`
	Big_endian bool   `yaml:"big_endian"`
	Data_type  string `yaml:"data_type"`
}

type SDRAMCacheSimfile struct {
	Name       string `yaml:"name"`
	Big_endian bool   `yaml:"big_endian"`
	Data_type  string `yaml:"data_type"`
}

type SDRAMCacheAddr struct {
	Bank         int    `yaml:"bank"`
	Chip         int    `yaml:"chip"`
	Offset       string `yaml:"offset"`
	Length       string `yaml:"length"`
	Length_bytes int
	Defined      bool
}

// This function checks the syntax in the mem.yaml file and it applies the
// read values to *line
func (line *SDRAMCacheLine) UnmarshalYAML(unmarshal func(interface{}) error) (err error) {
	type raw_line struct {
		When       []string          `yaml:"when"`
		Unless     []string          `yaml:"unless"`
		Name       string            `yaml:"name"`
		Data_width int               `yaml:"data_width"`
		Blocks     SDRAMCacheCfg     `yaml:"blocks"`
		At         SDRAMCacheAddr    `yaml:"at"`
		Rw         bool              `yaml:"rw"`
		Flush      SDRAMCacheFlush   `yaml:"flush"`
		Simfile    SDRAMCacheSimfile `yaml:"simfile"`
	}
	err = common.Validator{
		Context: "cache line",
		Valid:   []string{"name", "when", "unless", "data_width", "blocks", "at", "rw", "flush", "simfile"},
	}.Validate(unmarshal)
	if err != nil {
		return err
	}
	var aux raw_line
	if err := unmarshal(&aux); err != nil {
		return err
	}
	line.When = aux.When
	line.Unless = aux.Unless
	line.Name = aux.Name
	line.Data_width = aux.Data_width
	line.Blocks = aux.Blocks
	line.At = aux.At
	line.Rw = aux.Rw
	line.Flush = aux.Flush
	line.Simfile = aux.Simfile
	if line.Name == "" {
		return fmt.Errorf("cache line entries must a name")
	}
	return nil
}

func (flush *SDRAMCacheFlush) UnmarshalYAML(unmarshal func(interface{}) error) (err error) {
	type raw_flush struct {
		Enable      bool     `yaml:"enable"`
		Invalidates []string `yaml:"invalidates"`
	}
	err = common.Validator{
		Context: "cache flush",
		Valid:   []string{"enable", "invalidates"},
	}.Validate(unmarshal)
	if err != nil {
		return err
	}
	var aux raw_flush
	if err := unmarshal(&aux); err != nil {
		return err
	}
	flush.Enable = aux.Enable
	flush.Invalidates = aux.Invalidates
	return nil
}

func (bus *BRAMBus) UnmarshalYAML(unmarshal func(interface{}) error) (err error) {
	type raw_bram struct {
		When       []string      `yaml:"when"`
		Unless     []string      `yaml:"unless"`
		Name       string        `yaml:"name"`
		Size       interface{}   `yaml:"size"`
		Addr_width int           `yaml:"addr_width"`
		Data_width int           `yaml:"data_width"`
		Rw         bool          `yaml:"rw"`
		We         string        `yaml:"we"`
		Latch      string        `yaml:"latch"`
		Addr       string        `yaml:"addr"`
		Din        string        `yaml:"din"`
		Dout       string        `yaml:"dout"`
		Simfile    BRAMSimfile   `yaml:"simfile"`
		Prom       bool          `yaml:"prom"`
		Ioctl      BRAMBus_Ioctl `yaml:"ioctl"`
		Dual_port  struct {
			Name     string `yaml:"name"`
			Addr     string `yaml:"addr"`
			Din      string `yaml:"din"`
			Dout     string `yaml:"dout"`
			Rw       bool   `yaml:"rw"`
			We       string `yaml:"we"`
			Latch    string `yaml:"latch"`
			AddrFull string
		} `yaml:"dual_port"`
		ROM struct {
			Offset string `yaml:"offset"`
		} `yaml:"rom"`
	}
	err = common.Validator{
		Context: "BRAM bus",
		Valid: []string{"when", "unless", "name", "size", "addr_width", "data_width", "rw", "we", "latch",
			"addr", "din", "dout", "simfile", "prom", "ioctl", "dual_port", "rom"},
	}.Validate(unmarshal)
	if err != nil {
		return err
	}
	var aux raw_bram
	if err := unmarshal(&aux); err != nil {
		return err
	}
	bus.When = aux.When
	bus.Unless = aux.Unless
	bus.Name = aux.Name
	bus.Size = aux.Size
	bus.Addr_width = aux.Addr_width
	bus.Data_width = aux.Data_width
	bus.Rw = aux.Rw
	bus.We = aux.We
	bus.Latch = aux.Latch
	bus.Addr = aux.Addr
	bus.Din = aux.Din
	bus.Dout = aux.Dout
	bus.Simfile = aux.Simfile
	bus.Prom = aux.Prom
	bus.Ioctl = aux.Ioctl
	bus.Dual_port = aux.Dual_port
	bus.ROM = aux.ROM
	return nil
}

func (bus *SDRAMBus) UnmarshalYAML(unmarshal func(interface{}) error) (err error) {
	type raw_bus struct {
		When       []string        `yaml:"when"`
		Unless     []string        `yaml:"unless"`
		Name       string          `yaml:"name"`
		Offset     string          `yaml:"offset"`
		Latch      string          `yaml:"latch"`
		Addr       string          `yaml:"addr"`
		Addr_width int             `yaml:"addr_width"`
		Data_width int             `yaml:"data_width"`
		Cache_size interface{}     `yaml:"cache_size"`
		Transform  bool            `yaml:"transform"`
		Rw         bool            `yaml:"rw"`
		Dont_erase bool            `yaml:"do_not_erase"`
		Dsn        string          `yaml:"dsn"`
		Din        string          `yaml:"din"`
		Cs         string          `yaml:"cs"`
		Gfx        string          `yaml:"gfx_sort"`
		Gfx_en     string          `yaml:"gfx_sort_en"`
		Simfile    SDRAMBusSimfile `yaml:"simfile"`
		Region     BusRegion       `yaml:"region"`
	}
	err = common.Validator{
		Context: "SDRAM bus",
		Valid: []string{"when", "unless", "name", "offset", "latch", "addr", "addr_width", "data_width",
			"cache_size", "transform", "rw", "do_not_erase", "dsn", "din", "cs", "gfx_sort",
			"gfx_sort_en", "simfile", "region"},
	}.Validate(unmarshal)
	if err != nil {
		return err
	}
	var aux raw_bus
	if err := unmarshal(&aux); err != nil {
		return err
	}
	bus.When = aux.When
	bus.Unless = aux.Unless
	bus.Name = aux.Name
	bus.Offset = aux.Offset
	bus.Latch = aux.Latch
	bus.Addr = aux.Addr
	bus.Addr_width = aux.Addr_width
	bus.Data_width = aux.Data_width
	bus.Cache_size = aux.Cache_size
	bus.Transform = aux.Transform
	bus.Rw = aux.Rw
	bus.Dont_erase = aux.Dont_erase
	bus.Dsn = aux.Dsn
	bus.Din = aux.Din
	bus.Cs = aux.Cs
	bus.Gfx = aux.Gfx
	bus.Gfx_en = aux.Gfx_en
	bus.Simfile = aux.Simfile
	bus.Region = aux.Region
	return nil
}

func (dl *DownloadCfg) UnmarshalYAML(unmarshal func(interface{}) error) (err error) {
	type raw_dl struct {
		Pre_addr  bool     `yaml:"pre_addr"`
		Post_addr bool     `yaml:"post_addr"`
		Post_data bool     `yaml:"post_data"`
		Noswab    bool     `yaml:"noswab"`
		Prom      []string `yaml:"prom"`
	}
	err = common.Validator{
		Context: "download",
		Valid:   []string{"pre_addr", "post_addr", "post_data", "noswab", "prom"},
	}.Validate(unmarshal)
	if err != nil {
		return err
	}
	// start from the current values so that a download section merges with
	// the one of an included file, as yaml does for plain structs
	aux := raw_dl{dl.Pre_addr, dl.Post_addr, dl.Post_data, dl.Noswab, dl.Prom}
	if err := unmarshal(&aux); err != nil {
		return err
	}
	for _, name := range aux.Prom {
		if strings.TrimSpace(name) == "" {
			return fmt.Errorf("download.prom region names cannot be empty")
		}
	}
	dl.Pre_addr = aux.Pre_addr
	dl.Post_addr = aux.Post_addr
	dl.Post_data = aux.Post_data
	dl.Noswab = aux.Noswab
	dl.Prom = aux.Prom
	return nil
}

func (r *BusRegion) UnmarshalYAML(unmarshal func(interface{}) error) (err error) {
	var name string
	if unmarshal(&name) == nil {
		if strings.TrimSpace(name) == "" {
			return fmt.Errorf("region name cannot be empty")
		}
		r.Name = name
		return nil
	}
	type raw_region struct {
		Name       string      `yaml:"name"`
		Interleave interface{} `yaml:"interleave"`
	}
	err = common.Validator{
		Context: "bus region",
		Valid:   []string{"name", "interleave"},
	}.Validate(unmarshal)
	if err != nil {
		return fmt.Errorf("region must be a name or a map with name and interleave: %w", err)
	}
	var aux raw_region
	if err := unmarshal(&aux); err != nil {
		return err
	}
	if strings.TrimSpace(aux.Name) == "" {
		return fmt.Errorf("region name cannot be empty")
	}
	r.Name = aux.Name
	if aux.Interleave != nil {
		r.Interleave = fmt.Sprint(aux.Interleave)
		r.Interleave_bytes, err = parse_memory_size(r.Interleave)
		if err != nil {
			return fmt.Errorf("region interleave: %w", err)
		}
	}
	return nil
}

func (sim *BRAMSimfile) UnmarshalYAML(unmarshal func(interface{}) error) (err error) {
	type raw_sim struct {
		Big_endian bool `yaml:"big_endian"`
	}
	err = common.Validator{
		Context: "BRAM simfile",
		Valid:   []string{"big_endian"},
	}.Validate(unmarshal)
	if err != nil {
		return err
	}
	var aux raw_sim
	if err := unmarshal(&aux); err != nil {
		return err
	}
	sim.Enabled = true
	sim.Big_endian = aux.Big_endian
	return nil
}

func (sim *SDRAMBusSimfile) UnmarshalYAML(unmarshal func(interface{}) error) (err error) {
	type raw_sim struct {
		Name       string `yaml:"name"`
		Big_endian bool   `yaml:"big_endian"`
		Data_type  string `yaml:"data_type"`
	}
	err = common.Validator{
		Context: "SDRAM bus simfile",
		Valid: []string{"name", "big_endian", "data_type"},
	}.Validate(unmarshal)
	if err != nil {
		return err
	}
	var aux raw_sim
	if err := unmarshal(&aux); err != nil {
		return err
	}
	sim.Name = aux.Name
	sim.Big_endian = aux.Big_endian
	sim.Data_type = aux.Data_type
	return nil
}

func (cfg *SDRAMCacheCfg) UnmarshalYAML(unmarshal func(interface{}) error) (err error) {
	type raw_cfg struct {
		Count  int                   `yaml:"count"`
		Size   interface{}           `yaml:"size"`
		Select []SDRAMCacheCfgSelect `yaml:"select"`
	}
	err = common.Validator{
		Context: "cache blocks",
		Valid: []string{"count", "size", "select"},
	}.Validate(unmarshal)
	if err != nil {
		return err
	}
	var aux raw_cfg
	if err := unmarshal(&aux); err != nil {
		return err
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
		if each.Size != "" {
			cfg.Size = each.Size
		}
	}
	return nil
}

func (sel *SDRAMCacheCfgSelect) UnmarshalYAML(unmarshal func(interface{}) error) (err error) {
	type raw_select struct {
		When   []string    `yaml:"when"`
		Unless []string    `yaml:"unless"`
		Count  int         `yaml:"count"`
		Size   interface{} `yaml:"size"`
	}
	err = common.Validator{
		Context: "cache blocks select",
		Valid: []string{"when", "unless", "count", "size"},
	}.Validate(unmarshal)
	if err != nil {
		return err
	}
	var aux raw_select
	if err := unmarshal(&aux); err != nil {
		return err
	}
	sel.When = aux.When
	sel.Unless = aux.Unless
	sel.Count = aux.Count
	if aux.Size != nil {
		sel.Size = fmt.Sprint(aux.Size)
	}
	return nil
}

func (sim *SDRAMCacheSimfile) UnmarshalYAML(unmarshal func(interface{}) error) (err error) {
	type raw_sim struct {
		Name       string `yaml:"name"`
		Big_endian bool   `yaml:"big_endian"`
		Data_type  string `yaml:"data_type"`
	}
	err = common.Validator{
		Context: "simfile",
		Valid: []string{"name", "big_endian", "data_type"},
	}.Validate(unmarshal)
	if err != nil {
		return err
	}
	var aux raw_sim
	if err := unmarshal(&aux); err != nil {
		return err
	}
	sim.Name = aux.Name
	sim.Big_endian = aux.Big_endian
	sim.Data_type = aux.Data_type
	return nil
}

func (addr *SDRAMCacheAddr) UnmarshalYAML(unmarshal func(interface{}) error) (err error) {
	type raw_addr struct {
		Bank   int    `yaml:"bank"`
		Chip   int    `yaml:"chip"`
		Offset string `yaml:"offset"`
		Length string `yaml:"length"`
	}
	err = common.Validator{
		Context: "cache line address",
		Valid: []string{"bank", "chip", "offset", "length"},
	}.Validate(unmarshal)
	if err != nil {
		return err
	}
	var aux raw_addr
	if err := unmarshal(&aux); err != nil {
		return err
	}
	addr.Defined = true
	addr.Bank = aux.Bank
	addr.Chip = aux.Chip
	addr.Offset = aux.Offset
	addr.Length = aux.Length
	return nil
}

type Optional interface {
	Enabled() bool
}
