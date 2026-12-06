/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-9-2022 */

package mem

import (
	"bufio"
	"bytes"
	"errors"
	"fmt"
	"log"
	"math/bits"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"text/template"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
	"jotego/jtframe/mra"

	"github.com/Masterminds/sprig/v3" // more template functions
	"gopkg.in/yaml.v2"                // do not upgrade to v3. See issue #904
)

func Run(args Args) (e error) {
	var cfg MemConfig
	Verbose = args.Verbose
	var extra_macros []string
	if args.Nodbg {
		if Verbose {
			fmt.Println("Defining macro JTFRAME_RELEASE")
		}
		extra_macros = []string{macros.JTFRAME_RELEASE}
	}
	macros.MakeMacros(args.Core, args.Target, extra_macros...)
	if e := ParseFile(args.Core, "mem.yaml", &cfg); e != nil {
		// the mem.yaml file does not exist, that's
		// normally ok
		fmt.Println(e)
		os.Exit(1)
	}
	if e = bankOffset(&cfg, args.Core); e != nil {
		return e
	}
	if e = cfg.make_region_map(); e != nil {
		return e
	}
	// Checks
	if e = cfg.check_sdram(); e != nil {
		return e
	}
	if e = cfg.check_bram(); e != nil {
		return e
	}
	cfg.calc_prom_we()
	// Data arrangement
	fill_implicit_ports(&cfg)
	if _, e = make_ioctl(&cfg); e != nil {
		return e
	}
	cfg.fill_gfx_sort()
	// Fill the clock configuration
	make_clocks(&cfg)
	// Audio configuration
	e = Make_audio(&cfg, args.Core, args.get_path("", false))
	if e != nil {
		return e
	}
	// Execute the template
	cfg.Core = args.Core
	e = make_sdram(args, &cfg)
	if e != nil {
		return e
	}
	e = add_game_ports(args, &cfg)
	if e != nil {
		return e
	}
	e = make_dump2bin(args.Core, &cfg)
	if e != nil {
		return e
	}
	return nil
}

func (arg Args) get_path(fname string, prefix bool) string {
	if prefix {
		fname = "jt" + arg.Core + fname
	}
	if arg.Local {
		return fname
	}
	out_path := filepath.Join(os.Getenv("CORES"), arg.Core, arg.Target)
	os.MkdirAll(out_path, 0777) // derivative cores may not have a permanent hdl folder
	return filepath.Join(out_path, fname)
}

// Template helper functions: implementation of "Bus" interface (see types.go)
func (bus SDRAMBus) Get_aw() int       { return bus.Addr_width }
func (bus BRAMBus) Get_aw() int        { return bus.Addr_width }
func (bus AudioCh) Get_aw() int        { return bus.Data_width }
func (bus SDRAMBus) Get_dw() int       { return bus.Data_width }
func (bus BRAMBus) Get_dw() int        { return bus.Data_width }
func (bus AudioCh) Get_dw() int        { return bus.Data_width }
func (bus SDRAMCacheLine) Get_dw() int { return bus.Data_width }
func (bus SDRAMCacheLine) Get_aw() int { return cache_line_aw(bus) }
func (bus SDRAMBus) Get_dname() string { return bus.Name + "_data" }
func (bus BRAMBus) Get_dname() string {
	if bus.ROM.Offset != "" {
		return bus.Name + "_data"
	} else {
		return bus.Name + "_dout"
	}
}
func (bus AudioCh) Get_dname() string          { return bus.Name }
func (bus SDRAMCacheLine) Get_dname() string   { return bus.Name }
func (bus SDRAMBus) Is_wr() bool               { return bus.Rw }
func (bus AudioCh) Is_wr() bool                { return false }
func (bus BRAMBus) Is_wr() bool                { return bus.Rw || bus.Dual_port.Rw }
func (bus SDRAMCacheLine) Is_wr() bool         { return bus.Rw }
func (bus SDRAMBus) Is_nbits(n int) bool       { return bus.Data_width == n }
func (bus BRAMBus) Is_nbits(n int) bool        { return bus.Data_width == n }
func (bus AudioCh) Is_nbits(n int) bool        { return bus.Data_width == n }
func (bus SDRAMCacheLine) Is_nbits(n int) bool { return bus.Data_width == n }

func addr_range(bus Bus) string {
	return fmt.Sprintf("[%2d:%d]", bus.Get_aw()-1, cache_data_aw0(bus.Get_dw()))
}

func data_range(bus Bus) string {
	return fmt.Sprintf("[%2d:0]", bus.Get_dw()-1)
}

func slot_addr_width(bus SDRAMBus) string {
	if bus.Data_width == 8 {
		return fmt.Sprintf("%2d", bus.Addr_width)
	} else {
		return fmt.Sprintf("%2d", bus.Addr_width-1)
	}
}

func cache_line_span_bytes(line SDRAMCacheLine) int {
	if line.Span_bytes != 0 {
		return line.Span_bytes
	}
	return line.At.Length_bytes
}

func cache_line_aw(line SDRAMCacheLine) int {
	span_bytes := cache_line_span_bytes(line)
	if span_bytes == 0 {
		return 0
	}
	return bits.Len(uint(span_bytes)) - 1
}

func cache_data_aw0(dw int) int {
	switch dw {
	case 8:
		return 0
	case 16:
		return 1
	case 32:
		return 2
	case 64:
		return 3
	case 128:
		return 4
	default:
		return 0
	}
}

func cache_line_addr_range(line SDRAMCacheLine) string {
	aw0 := cache_data_aw0(line.Data_width)
	return fmt.Sprintf("[%2d:%d]", cache_line_aw(line)-1, aw0)
}

func cache_line_uses_banked_at(line SDRAMCacheLine) bool {
	return line.At.Defined || line.At.Length != "" || line.At.Offset != "" || line.At.Bank != 0 || line.At.Chip != 0
}

func cache_bank_size_bytes() int64 {
	if macros.IsSet("JTFRAME_SDRAM_LARGE") || macros.IsSet("JTFRAME_SDRAM_XL") {
		return 16 * 1024 * 1024
	}
	return 8 * 1024 * 1024
}

func cache_total_sdram_bytes() int {
	if macros.IsSet("JTFRAME_SDRAM_XL") {
		return int(cache_bank_size_bytes() << 3)
	}
	return int(cache_bank_size_bytes() << 2)
}

func data_name(bus Bus) string     { return bus.Get_dname() }
func writeable(bus Bus) bool       { return bus.Is_wr() }
func is_nbits(bus Bus, n int) bool { return bus.Is_nbits(n) }
func byte_en_width(dw int) int     { return dw >> 3 }
func bram_latch_input(latch string) int {
	switch latch {
	case "inputs", "all":
		return 1
	default:
		return 0
	}
}
func bram_latch_output(latch string) int {
	switch latch {
	case "outputs", "all":
		return 1
	default:
		return 0
	}
}
func valid_bram_latch(latch string) bool {
	switch latch {
	case "", "none", "inputs", "outputs", "all":
		return true
	default:
		return false
	}
}
func cache_inval_mask(lines []SDRAMCacheLine, source int) string {
	mask := 0
	if source < len(lines) {
		targets := make(map[string]bool, len(lines[source].Flush.Invalidates))
		for _, each := range lines[source].Flush.Invalidates {
			targets[each] = true
		}
		for k, each := range lines {
			if targets[each.Name] {
				mask |= 1 << k
			}
		}
	}
	return fmt.Sprintf("8'b%08b", mask)
}

var funcMap = template.FuncMap{
	"addr_range":            addr_range,
	"cache_line_aw":         cache_line_aw,
	"cache_line_addr_range": cache_line_addr_range,
	"cache_inval_mask":      cache_inval_mask,
	"data_range":            data_range,
	"slot_addr_width":       slot_addr_width,
	"data_name":             data_name,
	"writeable":             writeable,
	"is_nbits":              is_nbits,
	"byte_en_width":         byte_en_width,
	"bram_latch_input":      bram_latch_input,
	"bram_latch_output":     bram_latch_output,
}

// ParseFile reads the file and the ones it includes, then filters and
// normalizes the result once
func ParseFile(core, filename string, cfg *MemConfig) error {
	if err := read_with_includes(core, filename, cfg); err != nil {
		return err
	}
	delete_optional(cfg)
	cfg.normalize_sdram_banks()
	cfg.normalize_bram_data_width()
	if err := cfg.normalize_bram(); err != nil {
		return err
	}
	if err := cfg.check_gfx_sort(); err != nil {
		return err
	}
	return nil
}

func (cfg *MemConfig) normalize_sdram_banks() {
	for k, bank := range cfg.SDRAM.Banks {
		ram_cnt := 0
		for j, each := range bank.Buses {
			if each.Rw {
				ram_cnt++
			}
			if each.Data_width == 0 {
				cfg.SDRAM.Banks[k].Buses[j].Data_width = 8
			}
		}
		if ram_cnt > 0 {
			cfg.SDRAM.Banks[k].MemType = fmt.Sprintf("ram%d", ram_cnt)
		} else {
			cfg.SDRAM.Banks[k].MemType = "rom"
		}
	}
}

func (cfg *MemConfig) normalize_bram_data_width() {
	for k, each := range cfg.BRAM {
		if each.Data_width == 0 {
			cfg.BRAM[k].Data_width = 8
		}
	}
}

func (cfg *MemConfig) check_gfx_sort() error {
	for _, bank := range cfg.SDRAM.Banks {
		for _, each := range bank.Buses {
			switch each.Gfx {
			case "", "hvvv", "hvvvx", "hvvvxx",
				"hvvvv", "hvvvvx", "hvvvvxx",
				"hhvvv", "hhvvvv", "hhvvvx", "hhvvvvx", "hhvvvxx", "hhvvvvxx",
				"vhhvvv", "vhhvvvx", "vhhvvvxx":
			default:
				return fmt.Errorf("Unsupported gfx_sort %s", each.Gfx)
			}
		}
	}
	return nil
}

func (cfg *MemConfig) normalize_bram() error {
	for k := range cfg.BRAM {
		bram := &cfg.BRAM[k]
		if !valid_bram_latch(bram.Latch) {
			return fmt.Errorf("BRAM %s has unsupported latch value %q", bram.Name, bram.Latch)
		}
		if !valid_bram_latch(bram.Dual_port.Latch) {
			return fmt.Errorf("BRAM %s dual port %s has unsupported latch value %q", bram.Name, bram.Dual_port.Name, bram.Dual_port.Latch)
		}
		if bram.Simfile.Big_endian && bram.Data_width == 8 {
			return fmt.Errorf("BRAM %s cannot use simfile.big_endian with 8-bit data width", bram.Name)
		}
		if bram.Size == nil {
			continue
		}
		if bram.Addr_width != 0 {
			return fmt.Errorf("BRAM %s cannot define both size and addr_width", bram.Name)
		}

		size_bytes, err := parse_memory_size(fmt.Sprint(bram.Size))
		if err != nil {
			return fmt.Errorf("invalid size for BRAM %s: %w", bram.Name, err)
		}
		if size_bytes > 512*1024 {
			return fmt.Errorf("invalid size for BRAM %s: size %d bytes exceeds 512kB", bram.Name, size_bytes)
		}
		if size_bytes&(size_bytes-1) != 0 {
			return fmt.Errorf("invalid size for BRAM %s: size %d bytes is not an exact power of two", bram.Name, size_bytes)
		}
		bram.Addr_width = bits.Len(uint(size_bytes)) - 1
	}
	return nil
}

func read_with_includes(core, filename string, cfg *MemConfig) error {
	if err := read_yaml(core, filename, cfg); err != nil {
		return err
	}
	if err := parse_include_files(core, cfg); err != nil {
		return err
	}
	// Reload the YAML to overwrite values that the included files may have set
	return read_yaml(core, filename, cfg)
}

// included files must exist and parse well. Only the top file may be missing
func parse_include_files(core string, cfg *MemConfig) error {
	include_copy := make([]Include, len(cfg.Include))
	copy(include_copy, cfg.Include)
	for _, entry := range include_copy {
		if entry.File == "" && entry.Core == "" {
			continue
		}
		if entry.File == "" {
			entry.File = "mem.yaml"
		}
		if entry.Core == "" {
			entry.Core = core
		}
		fname := common.ConfigFilePath(entry.Core, entry.File)
		if !common.FileExists(fname) {
			return fmt.Errorf("jtframe mem: %s includes %s, which does not exist", core, fname)
		}
		// a file without an include list must not inherit the previous one
		cfg.Include = nil
		if e := read_with_includes(entry.Core, entry.File, cfg); e != nil {
			return fmt.Errorf("%w\n\twhile parsing the file included by %s", e, core)
		}
	}
	return nil
}

// used for testing the yaml package
func unmarshal(buffer []byte, storage any) error {
	return yaml.Unmarshal(buffer, storage)
}

func read_yaml(core, filename string, cfg *MemConfig) (e error) {
	filename = common.ConfigFilePath(core, filename)
	buf, e := os.ReadFile(filename)
	if e != nil {
		if errors.Is(e, os.ErrNotExist) {
			log.Println(e)
			return nil
		}
		return e
	}
	if Verbose {
		fmt.Println("Read ", filename)
	}
	e = unmarshal(buf, cfg)
	if e != nil {
		return fmt.Errorf("jtframe mem: cannot parse file\n\t%s\n\t%w", filename, e)
	}
	if Verbose {
		fmt.Println("jtframe mem: memory configuration:")
		fmt.Println(*cfg)
		fmt.Println()
	}
	return nil
}

func delete_optional(cfg *MemConfig) {
	delete_optional_bram(cfg)
	delete_optional_sdram(cfg)
	delete_optional_ioctl(cfg.BRAM)
}

func delete_optional_sdram(cfg *MemConfig) {
	for k, _ := range cfg.SDRAM.Banks {
		total := len(cfg.SDRAM.Banks[k].Buses)
		if total == 0 {
			continue
		}
		optional := make([]Optional, total)
		for j, _ := range cfg.SDRAM.Banks[k].Buses {
			optional[j] = &cfg.SDRAM.Banks[k].Buses[j]
		}
		enabled := find_enabled(optional)
		cfg.SDRAM.Banks[k].Buses = copy_enabled(cfg.SDRAM.Banks[k].Buses, enabled)
	}
	total := len(cfg.SDRAM.Cache_lanes)
	if total == 0 {
		return
	}
	optional := make([]Optional, total)
	for k := range cfg.SDRAM.Cache_lanes {
		optional[k] = &cfg.SDRAM.Cache_lanes[k]
	}
	enabled := find_enabled(optional)
	cfg.SDRAM.Cache_lanes = copy_enabled(cfg.SDRAM.Cache_lanes, enabled)
}

func delete_optional_bram(cfg *MemConfig) {
	total := len(cfg.BRAM)
	if total == 0 {
		return
	}
	optional := make([]Optional, total)
	for k, _ := range cfg.BRAM {
		optional[k] = &cfg.BRAM[k]
	}
	enabled := find_enabled(optional)
	cfg.BRAM = copy_enabled(cfg.BRAM, enabled)
}

func delete_optional_ioctl(all_bram []BRAMBus) {
	for k, _ := range all_bram {
		if !all_bram[k].Ioctl.Enabled() {
			if Verbose {
				fmt.Printf("Delete IOCTL data for BRAM bus %s\n", all_bram[k].Name)
			}
			all_bram[k].Ioctl = BRAMBus_Ioctl{}
		}
	}
}

func find_enabled(all_items []Optional) (enabled []int) {
	enabled = make([]int, 0, len(all_items))
	for k, item := range all_items {
		if item.Enabled() {
			enabled = append(enabled, k)
		}
	}
	return enabled
}

func copy_enabled[Slice ~[]E, E any](ref Slice, valid []int) (copy Slice) {
	if len(valid) > len(ref) {
		panic(fmt.Errorf("Not enough elements in ref slice"))
	}
	if len(valid) == len(ref) {
		return ref
	}
	copy = make(Slice, 0, len(valid))
	for _, copy_idx := range valid {
		copy = append(copy, ref[copy_idx])
	}
	return copy
}

func make_sdram(finder path_finder, cfg *MemConfig) (e error) {
	tpath := filepath.Join(os.Getenv("JTFRAME"), "hdl", "inc")
	game_sdram := filepath.Join(tpath, "game_sdram.v")
	game_audio := filepath.Join(tpath, "game_audio.v")
	ioctl_dump := filepath.Join(tpath, "ioctl_dump.v")
	prom_dwnld := filepath.Join(tpath, "prom_dwnld.v")
	t := template.New("game_sdram.v").Funcs(funcMap).Funcs(sprig.FuncMap())
	t.Funcs(audio_template_functions)
	_, e = t.ParseFiles(game_audio, game_sdram, ioctl_dump, prom_dwnld)
	if e != nil {
		return e
	}
	var buffer bytes.Buffer
	if e = t.Execute(&buffer, cfg); e != nil {
		return e
	}
	// Dump the file
	outpath := finder.get_path("_game_sdram.v", true)
	os.WriteFile(outpath, buffer.Bytes(), 0644)
	return nil
}

func add_game_ports(args Args, cfg *MemConfig) (e error) {
	make_inc := false
	found := false

	tpath := filepath.Join(os.Getenv("JTFRAME"), "hdl", "inc", "ports.v")
	t, e := template.New("ports.v").Funcs(funcMap).Funcs(sprig.FuncMap()).ParseFiles(tpath)
	if e != nil {
		return e
	}
	var buffer bytes.Buffer
	if e = t.Execute(&buffer, cfg); e != nil {
		return e
	}
	outpath := "jt" + args.Core + "_game.v"
	outpath = filepath.Join(os.Getenv("CORES"), args.Core, "hdl", outpath)
	f, err := os.Open(outpath)
	if err != nil {
		log.Println("jtframe mem: cannot update file ", outpath)
		make_inc = true
	} else {
		make_inc = false
		scanner := bufio.NewScanner(f)
		var bout bytes.Buffer
		ignore := false
		for scanner.Scan() {
			line := scanner.Text()
			if ignore && strings.Index(line, ");") >= 0 {
				ignore = false
			}
			if !ignore {
				bout.WriteString(line)
				bout.WriteByte(byte(0xA))
			}
			if !found && strings.Index(line, "/* jtframe mem_ports */") >= 0 { // simple comparison for now, change to regex in future
				found = true
				bout.Write(buffer.Bytes())
				ignore = true // will not copy lines until ); is found
			}
			if strings.Index(line, "`include \"mem_ports.inc\"") >= 0 || // manually added
				strings.Index(line, "`include \"jtframe_game_ports.inc\"") >= 0 /* in main JTFRAME include */ {
				make_inc = true
				break
			}
			if strings.Index(line, "`include \"jtframe_game_ports.inc\"") >= 0 {
				make_inc = true
				break
			}
		}
		f.Close()
		if found {
			os.WriteFile(outpath, bout.Bytes(), 0644)
		}
	}
	if make_inc || args.Make_inc {
		//outpath = filepath.Join(os.Getenv("CORES"), args.Core, "hdl/mem_ports.inc")
		outpath = args.get_path("mem_ports.inc", false)
		os.WriteFile(outpath, buffer.Bytes(), 0644)
	}
	if !found && !make_inc {
		log.Println("jtframe mem: the game file was not updated. jtframe_mem_ports line not found. Declare /* jtframe_mem_ports */ right before the end of the port list in the game module or include mem_ports.inc in the port list.")
	}
	return nil
}

func make_dump2bin(corename string, cfg *MemConfig) (e error) {
	if len(cfg.Ioctl.Buses) == 0 {
		return
	}
	tpath := filepath.Join(os.Getenv("JTFRAME"), "src", "jtframe", "mem", "dump2bin.sh")
	t, e := template.New("dump2bin.sh").Funcs(funcMap).Funcs(sprig.FuncMap()).ParseFiles(tpath)
	if e != nil {
		return e
	}
	var buffer bytes.Buffer
	if e = t.Execute(&buffer, cfg); e != nil {
		return e
	}
	// Dump the file
	outpath := filepath.Join(os.Getenv("CORES"), corename, "ver", "game")
	os.MkdirAll(outpath, 0777) // derivative cores may not have a permanent hdl folder
	outpath = filepath.Join(outpath, "dump2bin.sh")
	e = os.WriteFile(outpath, buffer.Bytes(), 0755)
	if e != nil {
		return e
	}
	if Verbose {
		fmt.Printf("%s created\n", outpath)
	}
	return nil
}

func bankOffset(cfg *MemConfig, corename string) (e error) {
	mra_cfg, e := mra.ParseTomlFile(corename)
	if e != nil {
		if os.IsNotExist(e) {
			return nil
		}
		return e
	}
	if len(mra_cfg.Header.Offset.Regions) == 0 {
		return nil
	}
	cfg.Balut = 1
	cfg.BalutEntries = len(mra_cfg.Header.Offset.Regions)
	cfg.Lutsh = mra_cfg.Header.Offset.Bits
	cfg.BalutReverse = mra_cfg.Header.Offset.Reverse
	cfg.header_regions = mra_cfg.Header.Offset.Regions
	return nil
}

func (cfg *MemConfig) check_sdram() error {
	cfg.SDRAM.Tag_ram = macros.IsSet("JTFRAME_SDRAM96")
	if len(cfg.SDRAM.Banks) > 0 && len(cfg.SDRAM.Cache_lanes) > 0 {
		return fmt.Errorf("jtframe mem: sdram.banks and sdram.cache-lanes cannot be defined at the same time")
	}
	if len(cfg.SDRAM.Banks) > 0 {
		if cfg.SDRAM.Big_endian {
			return fmt.Errorf("jtframe mem: sdram.big_endian is only valid with sdram.cache-lanes")
		}
		return cfg.check_banks()
	}
	if err := cfg.check_cache_lanes(); err != nil {
		return err
	}
	cfg.mark_all_banks_unused()
	return nil
}

func (cfg *MemConfig) check_banks() error {
	// Check that the arguments make sense
	if len(cfg.SDRAM.Banks) > 4 || len(cfg.SDRAM.Banks) == 0 {
		log.Fatalf("jtframe mem: the number of banks must be between 1 and 4 but %d were found.", len(cfg.SDRAM.Banks))
	}
	bad := false
	if cfg.Balut == 0 {
		for bank_count := 1; bank_count < 4; bank_count++ {
			if len(cfg.SDRAM.Banks) > bank_count {
				bank_str := fmt.Sprintf("JTFRAME_BA%d", bank_count)
				bad = bad || report_bad_int(bank_str+"_START")
				wen_macro := bank_str + "_WEN"
				for _, bank_bus := range cfg.SDRAM.Banks[bank_count].Buses {
					if bank_bus.Rw {
						if !macros.IsSet(wen_macro) {
							fmt.Printf("Missing %s. Define it if using bank %d for R/W access\n", wen_macro, bank_count)
							bad = true
						}
					}
				}
			}

		}
	} else {
		if !macros.IsInt("JTFRAME_HEADER") {
			fmt.Println(`Missing JTFRAME_HEADER but the SDRAM banks are pointing to a region.
Set JTFRAME_HEADER in macros.def and define a [header.offset] in mame2mra.toml`)
		}
	}
	if bad {
		return fmt.Errorf("Errors detected in SDRAM definition in mem.yaml")
	}

	// Check that the required files are available
	for k, each := range cfg.SDRAM.Banks {
		total_slots := len(each.Buses)
		if total_slots == 0 {
			continue
		}
		total_ram := 0
		for bus_idx := range cfg.SDRAM.Banks[k].Buses {
			bus := &cfg.SDRAM.Banks[k].Buses[bus_idx]
			if _, e := ResolveSimfileDataWidth("SDRAM bus", bus.Name, bus.Data_width, bus.Simfile.Data_type, bus.Simfile.Big_endian); e != nil {
				return fmt.Errorf("jtframe mem: %w", e)
			}
			if e := check_bank_cache(bus); e != nil {
				return e
			}
			if bus.Data_width == 64 {
				if !bus.Cache_large {
					return fmt.Errorf("jtframe mem: SDRAM bus %s uses data_width 64 but requires a string cache_size for the large cache", bus.Name)
				}
				len_macro := fmt.Sprintf("JTFRAME_BA%d_LEN", k)
				if !macros.IsInt(len_macro) || macros.GetInt(len_macro) != 64 {
					return fmt.Errorf("jtframe mem: SDRAM bus %s uses data_width 64 but requires %s=64", bus.Name, len_macro)
				}
			}
			if bus.Rw {
				total_ram++
			}
		}
		filename := "jtframe_"
		if total_ram > 0 {
			filename += fmt.Sprintf("ram%d_", total_ram)
		} else {
			filename += "rom_"
		}
		filename += fmt.Sprintf("%dslot", total_slots)
		if total_slots > 1 {
			filename += "s"
		}
		filename += ".v"
		// Check that the file exists
		fullname := filepath.Join(os.Getenv("JTFRAME"), "hdl", "sdram", filename)
		f, err := os.Open(fullname)
		if err != nil {
			log.Fatalf("jtframe mem: mem.yaml requires the file %s. But this module doesn't exist.\nChecked in %s",
				filename, fullname)
		}
		if total_ram > 4 {
			log.Printf("jtframe mem: bank %d uses %d slots. For better performance balances the load so no bank gets more than 4 slots.", k, total_slots)
		}
		f.Close()
	}
	for k := range 4 {
		// Mark each bank as used or unused
		if k < len(cfg.SDRAM.Banks) {
			cfg.Unused[k] = len(cfg.SDRAM.Banks[k].Buses) == 0
		} else {
			cfg.Unused[k] = true
		}
	}
	return nil
}

func check_bank_cache(bus *SDRAMBus) error {
	bus.Cache_large = false
	if bus.Cache_size == nil {
		return nil
	}
	switch value := bus.Cache_size.(type) {
	case int:
		if value < 0 {
			return fmt.Errorf("jtframe mem: SDRAM bus %s uses an invalid cache_size %d", bus.Name, value)
		}
		if bus.Rw && value != 0 {
			return fmt.Errorf("jtframe mem: SDRAM bus %s enables cache_size but is read/write", bus.Name)
		}
		return nil
	case string:
		size, e := parse_memory_size(value)
		if e != nil {
			return fmt.Errorf("jtframe mem: SDRAM bus %s uses an invalid cache_size %q", bus.Name, value)
		}
		if size < 1024 {
			return fmt.Errorf("jtframe mem: SDRAM bus %s cache_size must be at least 1kB", bus.Name)
		}
		if size&(size-1) != 0 {
			return fmt.Errorf("jtframe mem: SDRAM bus %s cache_size must be an exact power of two", bus.Name)
		}
		max_size := 0
		if bus.Addr_width >= 3 {
			max_size = 1 << (bus.Addr_width - 3)
		}
		if size > max_size {
			return fmt.Errorf("jtframe mem: SDRAM bus %s cache_size %d bytes exceeds one eighth of its %d-bit address space (%d bytes)", bus.Name, size, bus.Addr_width, max_size)
		}
		if bus.Rw {
			return fmt.Errorf("jtframe mem: SDRAM bus %s enables cache_size but is read/write", bus.Name)
		}
		bus.Cache_large = true
		bus.Cache_size = size
		return nil
	default:
		return fmt.Errorf("jtframe mem: SDRAM bus %s uses an invalid cache_size", bus.Name)
	}
}

func (cfg *MemConfig) check_cache_lanes() error {
	if len(cfg.SDRAM.Cache_lanes) == 0 || len(cfg.SDRAM.Cache_lanes) > 8 {
		return fmt.Errorf("jtframe mem: the number of cache-lanes must be between 1 and 8 but %d were found", len(cfg.SDRAM.Cache_lanes))
	}
	param_values := make(map[string]string, len(cfg.Params))
	for _, each := range cfg.Params {
		if each.Value != "" {
			param_values[each.Name] = each.Value
		} else {
			param_values[each.Name] = "`" + each.Name
		}
	}
	restore_macros := macros.Backup()
	defer restore_macros()
	for name, value := range param_values {
		macros.Set(name, value)
	}
	total_cache, max_cache_size, err := cfg.parse_cache_lanes(param_values)
	if err != nil {
		return err
	}
	if err := cfg.check_cache_invalidation(param_values); err != nil {
		return err
	}
	if total_cache > 512*1024 {
		return fmt.Errorf("jtframe mem: cache-lanes use %d bytes of BRAM, which must stay below 512kB", total_cache)
	}
	burst_len := max_cache_size
	if cfg.SDRAM.Burst != "" {
		var err error
		burst_len, err = parse_memory_size(cfg.SDRAM.Burst)
		if err != nil {
			return fmt.Errorf("jtframe mem: invalid sdram.burst: %w", err)
		}
	} else {
		cfg.SDRAM.Burst = format_memory_size(max_cache_size)
	}
	if burst_len&(burst_len-1) != 0 {
		return fmt.Errorf("jtframe mem: burst size %d bytes is not an exact power of two", burst_len)
	}
	burst_limit := 512
	if macros.IsSet("JTFRAME_SDRAM_LARGE") || macros.IsSet("JTFRAME_SDRAM_XL") {
		burst_limit = 1024
	}
	if burst_len > burst_limit {
		return fmt.Errorf("jtframe mem: burst size %d bytes exceeds the %d-byte limit", burst_len, burst_limit)
	}
	cfg.SDRAM.Burst_len = burst_len
	if Verbose {
		cfg.report_cache_lanes(total_cache)
	}
	return nil
}

func (cfg *MemConfig) mark_all_banks_unused() {
	for k := range 4 {
		cfg.Unused[k] = true
	}
}

func ResolveSimfileDataWidth(kind, name string, data_width int, data_type string, big_endian bool) (int, error) {
	switch data_width {
	case 8, 16, 32, 64, 128:
	default:
		return 0, fmt.Errorf("%s %s uses unsupported data_width %d", kind, name, data_width)
	}

	data_type = strings.TrimSpace(strings.ToLower(data_type))
	switch data_type {
	case "":
	case "u16":
		return 16, nil
	case "u32":
		return 32, nil
	default:
		return 0, fmt.Errorf("%s %s uses unsupported simfile.data_type %q (use u16 or u32)", kind, name, data_type)
	}

	if !big_endian {
		return data_width, nil
	}
	if data_width == 8 {
		return 0, fmt.Errorf("%s %s cannot use simfile.big_endian with 8-bit data width", kind, name)
	}
	switch data_width {
	case 16, 32:
		return data_width, nil
	default:
		return 0, fmt.Errorf("%s %s uses data_width %d with simfile.big_endian; set simfile.data_type to u16 or u32", kind, name, data_width)
	}
}

func (cfg *MemConfig) parse_cache_lanes(param_values map[string]string) (total_cache, max_cache_size int, err error) {
	bank_size_bytes := cache_bank_size_bytes()
	total_sdram_bytes := cache_total_sdram_bytes()
	for k := range cfg.SDRAM.Cache_lanes {
		line := &cfg.SDRAM.Cache_lanes[k]
		line.Full_range = false
		line.Span_bytes = 0
		if line.Rw && k >= 4 {
			return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s enables rw, but only the first four cache-lanes may use rw", line.Name)
		}
		if line.Flush.Enable && !line.Rw {
			return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s enables flush, but flush requires rw", line.Name)
		}
		if line.Blocks.Count == 0 {
			return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s must define blocks.count and it cannot be zero", line.Name)
		}
		switch line.Data_width {
		case 8, 16, 32, 64, 128:
		default:
			return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s uses unsupported data_width %d", line.Name, line.Data_width)
		}
		if _, e := ResolveSimfileDataWidth("cache-lane", line.Name, line.Data_width, line.Simfile.Data_type, line.Simfile.Big_endian); e != nil {
			return 0, 0, fmt.Errorf("jtframe mem: %w", e)
		}
		if Verbose && cfg.SDRAM.Big_endian && line.Data_width != 32 {
			fmt.Printf("WARNING: sdram.big_endian only applies to 32-bit cache-lanes; %s uses %d bits and will force little-endian packing\n",
				line.Name, line.Data_width)
		}
		size_bytes, e := parse_memory_size(line.Blocks.Size)
		if e != nil {
			return 0, 0, fmt.Errorf("jtframe mem: invalid cache size for %s: %w", line.Name, e)
		}
		if size_bytes&(size_bytes-1) != 0 {
			return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s uses a cache size of %d bytes, which is not an exact power of two", line.Name, size_bytes)
		}
		if size_bytes < 16 {
			return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s uses a cache size of %d bytes, which must be at least 16", line.Name, size_bytes)
		}
		line.Blocks.Size_bytes = size_bytes
		if size_bytes > max_cache_size {
			max_cache_size = size_bytes
		}
		if cache_line_uses_banked_at(*line) {
			if line.At.Bank < 0 || line.At.Bank > 3 {
				return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s targets invalid SDRAM bank %d", line.Name, line.At.Bank)
			}
			if line.At.Chip != 0 && !macros.IsSet("JTFRAME_SDRAM_XL") {
				return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s uses at.chip, but JTFRAME_SDRAM_XL is not set", line.Name)
			}
			if line.At.Chip < 0 || line.At.Chip > 1 {
				return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s targets invalid SDRAM chip %d", line.Name, line.At.Chip)
			}
			length_bytes, e := parse_memory_size(line.At.Length)
			if e != nil {
				return 0, 0, fmt.Errorf("jtframe mem: invalid length for %s: %w", line.Name, e)
			}
			line.At.Length_bytes = length_bytes
			line.Span_bytes = length_bytes
			if line.At.Offset != "" && param_values[line.At.Offset] == "" {
				if !strings.HasPrefix(line.At.Offset, "0x") && !strings.HasPrefix(line.At.Offset, "0X") {
					return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s offset must match a parameter name or an explicit hexadecimal value", line.Name)
				}
				if _, e := strconv.ParseUint(line.At.Offset[2:], 16, 64); e != nil {
					return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s offset must match a parameter name or an explicit hexadecimal value", line.Name)
				}
			}
			offset_words, e := resolve_cache_lane_offset_words(line.At.Offset, param_values)
			if e != nil {
				return 0, 0, fmt.Errorf("jtframe mem: invalid offset for cache-lane %s: %w", line.Name, e)
			}
			offset_bytes := offset_words << 1
			if offset_bytes+int64(length_bytes) > bank_size_bytes {
				return 0, 0, fmt.Errorf("jtframe mem: cache-lane %s exceeds bank %d size (%d bytes offset + %d bytes length > %d bytes)", line.Name, line.At.Bank, offset_bytes, length_bytes, bank_size_bytes)
			}
		} else {
			line.At.Length_bytes = 0
			line.Full_range = true
			line.Span_bytes = total_sdram_bytes
		}
		line.Total = line.Blocks.Count * size_bytes
		total_cache += line.Total
	}
	return total_cache, max_cache_size, nil
}

func (cfg *MemConfig) check_cache_invalidation(param_values map[string]string) error {
	name_idx := make(map[string]int, len(cfg.SDRAM.Cache_lanes))
	for k, line := range cfg.SDRAM.Cache_lanes {
		name_idx[line.Name] = k
	}
	for src_idx, source := range cfg.SDRAM.Cache_lanes {
		if len(source.Flush.Invalidates) == 0 {
			continue
		}
		if !source.Flush.Enable {
			return fmt.Errorf("jtframe mem: cache-lane %s uses flush.invalidates, but flush.enable must be true", source.Name)
		}
		src_start, src_end, err := cache_lane_abs_range(source, param_values)
		if err != nil {
			return fmt.Errorf("jtframe mem: cache-lane %s flush.invalidates: %w", source.Name, err)
		}
		for _, target_name := range source.Flush.Invalidates {
			target_idx, found := name_idx[target_name]
			if !found {
				return fmt.Errorf("jtframe mem: cache-lane %s invalidates unknown cache-lane %s", source.Name, target_name)
			}
			if target_idx == src_idx {
				return fmt.Errorf("jtframe mem: cache-lane %s cannot invalidate itself", source.Name)
			}
			target := cfg.SDRAM.Cache_lanes[target_idx]
			if target.Rw {
				return fmt.Errorf("jtframe mem: cache-lane %s invalidates %s, but invalidation targets must be read-only", source.Name, target.Name)
			}
			tgt_start, tgt_end, err := cache_lane_abs_range(target, param_values)
			if err != nil {
				return fmt.Errorf("jtframe mem: cache-lane %s invalidate target %s: %w", source.Name, target.Name, err)
			}
			if src_end <= tgt_start || tgt_end <= src_start {
				return fmt.Errorf("jtframe mem: cache-lane %s invalidates %s, but their SDRAM ranges do not overlap", source.Name, target.Name)
			}
		}
	}
	return nil
}

func cache_lane_abs_range(line SDRAMCacheLine, param_values map[string]string) (start, end int64, err error) {
	if line.Full_range {
		return 0, int64(cache_total_sdram_bytes()), nil
	}
	offset_words, err := resolve_cache_lane_offset_words(line.At.Offset, param_values)
	if err != nil {
		return 0, 0, err
	}
	start = int64(line.At.Chip)*cache_bank_size_bytes()*4 + int64(line.At.Bank)*cache_bank_size_bytes() + (offset_words << 1)
	end = start + int64(line.At.Length_bytes)
	return start, end, nil
}

func resolve_cache_lane_offset_words(offset string, param_values map[string]string) (int64, error) {
	if offset == "" {
		return 0, nil
	}
	return macros.Eval(offset)
}

func (cfg *MemConfig) report_cache_lanes(total_cache int) {
	fmt.Println("SDRAM cache lanes:")
	fmt.Printf("%-12s %8s %8s %10s\n", "name", "blocks", "size", "total")
	for _, line := range cfg.SDRAM.Cache_lanes {
		fmt.Printf("%-12s %8d %8s %10s\n",
			line.Name,
			line.Blocks.Count,
			format_memory_size(line.Blocks.Size_bytes),
			format_memory_size(line.Total))
	}
	fmt.Printf("%-12s %8s %8s %10s\n", "TOTAL", "", "", format_memory_size(total_cache))
}

func format_memory_size(size_bytes int) string {
	if size_bytes%(1024*1024) == 0 {
		return fmt.Sprintf("%dMB", size_bytes/(1024*1024))
	}
	if size_bytes%1024 == 0 {
		return fmt.Sprintf("%dkB", size_bytes/1024)
	}
	return fmt.Sprintf("%dB", size_bytes)
}

func report_bad_int(macro_name string) bool {
	if !macros.IsInt(macro_name) {
		fmt.Printf("Missing or invalid %s\n", macro_name)
		return true
	}
	return false
}

func (cfg *MemConfig) check_bram() error {
	prom_cnt := 0
	for k, _ := range cfg.BRAM {
		bram := &cfg.BRAM[k]
		if !bram.Prom {
			continue
		}
		if bram.Data_width > 8 {
			return fmt.Errorf("PROM BRAM blocks must be 8-bit wide or less but BRAM %s requires %d bits", bram.Name, bram.Data_width)
		}
		if bram.Data_width > 8 {
			return fmt.Errorf("PROM BRAM blocks must be 8-bit wide or less but BRAM %s requires %d bits", bram.Name, bram.Data_width)
		}
		if bram.Dout == "" {
			bram.Dout = bram.Name + "_data"
		}
		prom_cnt++
	}
	return nil
}

func fill_implicit_ports(cfg *MemConfig) {
	implicit := make(map[string]bool)
	// get implicit names
	for _, bank := range cfg.SDRAM.Banks {
		for _, each := range bank.Buses {
			if each.Addr == "" {
				implicit[each.Name+"_addr"] = true
			}
			if each.Cs == "" {
				implicit[each.Name+"_cs"] = true
			}
			if each.Din == "" {
				implicit[each.Name+"_din"] = true
			}
			implicit[each.Name+"_data"] = true
		}
	}
	// Add some other ports
	for _, each := range []string{"LVBL", "LHBL", "HS", "VS"} {
		implicit[each] = true
	}
	// fmt.Println("Implicit ports:\n",implicit)
	// get explicit names in SDRAM/BRAM buses and added to the port list
	// ports keep the order in which they are found
	all := make(map[string]Port)
	order := make([]string, 0, 64)
	set := func(p Port) {
		if _, fnd := all[p.Name]; !fnd {
			order = append(order, p.Name)
		}
		all[p.Name] = p
	}
	add := func(p Port) {
		if p.Name == "" {
			return
		}
		if p.Name[0] >= '0' && p.Name[0] <= '9' {
			return
		} // not a name
		if p.Name[0] == '{' {
			return
		} // ignore compound buses
		// remove the brackets
		k := strings.Index(p.Name, "[")
		if k >= 0 {
			p.Name = p.Name[0:k]
		}
		if t, _ := implicit[p.Name]; t {
			return
		}
		old, fnd := all[p.Name]
		if Verbose {
			fmt.Printf("Adding port: %s\n", p.Name)
		}
		if fnd {
			if old.Input || p.Input { // overwrite if the port should be an input
				// required for JTKARNOV's objram_dout signal, which comes from one
				// BRAM and is used on another and is also an input to the game
				p.Input = true
				set(p)
			}
		} else {
			set(p)
		}
	}
	for _, each := range cfg.Ports {
		set(each)
	}
	for _, bank := range cfg.SDRAM.Banks {
		for _, each := range bank.Buses {
			if each.Cs != "" {
				add(Port{Name: each.Cs})
			}
			if each.Dsn != "" {
				add(Port{Name: each.Dsn, MSB: 1})
			}
			if each.Din != "" {
				add(Port{Name: each.Din, MSB: each.Data_width - 1})
			}
		}
	}
	for k, _ := range cfg.BRAM {
		each := &cfg.BRAM[k]
		bram_rom := !each.Rw && !each.Dual_port.Rw // BRAM used as ROM
		if each.Addr == "" {
			each.Addr = each.Name + "_addr"
		}
		if each.Rw {
			if each.Din == "" {
				each.Din = each.Name + "_din"
			}
		} else {
			each.Din = fmt.Sprintf("%d'd0", each.Data_width)
		}
		if each.We == "" && each.Rw {
			each.We = each.Name + "_we"
		}
		if each.Dout == "" {
			if bram_rom {
				each.Dout = each.Name + "_data"
			} else {
				each.Dout = each.Name + "_dout"
			}
		}
		add(Port{
			Name: each.Addr,
			MSB:  each.Addr_width - 1,
			LSB:  each.Data_width >> 4, // 8->0, 16->1
		})
		add(Port{
			Name: each.Din,
			MSB:  each.Data_width - 1,
		})
		add(Port{
			Name:  each.Dout,
			Input: true,
			MSB:   each.Data_width - 1,
		})
		if each.Rw {
			name := each.Name + "_we"
			if each.We != "" {
				name = each.We
			}
			we_port := Port{Name: name}
			if width := each.Data_width >> 3; width > 1 {
				we_port.MSB = width - 1
			}
			add(we_port)
		}
		if each.Dual_port.Name != "" {
			if each.Dual_port.Addr == "" {
				each.Dual_port.Addr = each.Dual_port.Name + "_addr"
			}
			if each.Dual_port.Dout == "" {
				each.Dual_port.Dout = each.Name + "2" + each.Dual_port.Name + "_data"
			}
			if each.Dual_port.Din == "" {
				each.Dual_port.Din = each.Dual_port.Name + "_dout"
			}
			add(Port{
				Name: each.Dual_port.Addr,
				MSB:  each.Addr_width - 1,
				LSB:  each.Data_width >> 4, // 8->0, 16->1
			})
			if each.Dual_port.Rw {
				add(Port{
					Name: each.Dual_port.Din,
					MSB:  each.Data_width - 1,
				})
				if each.Dual_port.We != "" {
					add(Port{
						Name: each.Dual_port.We,
						MSB:  (each.Data_width >> 3) - 1,
					})
				}
			} else {
				each.Dual_port.Din = fmt.Sprintf("%d'd0", each.Data_width)
				each.Dual_port.We = fmt.Sprintf("%d'd0", each.Data_width>>3)
			}
			add(Port{
				Name:  each.Dual_port.Dout,
				MSB:   each.Data_width - 1,
				Input: true,
			})
			// Fill the rest
			if strings.Index(each.Dual_port.Addr, "[") >= 0 {
				each.Dual_port.AddrFull = each.Dual_port.Addr
			} else {
				each.Dual_port.AddrFull = fmt.Sprintf("%s[%d:%d]", each.Dual_port.Addr, each.Addr_width-1, each.Data_width>>4)
			}
		}
	}
	cfg.Ports = make([]Port, 0, len(all))
	for _, name := range order {
		cfg.Ports = append(cfg.Ports, all[name])
	}
}

func make_ioctl(cfg *MemConfig) (int, error) {
	found := false
	dump_size := 0
	total_blocks := 0
	tosave := make([]*BRAMBus, len(cfg.BRAM))
	for k, each := range cfg.BRAM {
		if each.Ioctl.Order >= len(tosave) {
			fmt.Printf("ioctl.order is too big for element %s in mem.yaml\n", each.Name)
			os.Exit(1)
		}
		if each.Ioctl.Save {
			found = true
			if prev := tosave[each.Ioctl.Order]; prev != nil {
				return 0, fmt.Errorf("mem.yaml: BRAM %s and %s use the same ioctl.order (%d)",
					prev.Name, each.Name, each.Ioctl.Order)
			}
			tosave[each.Ioctl.Order] = &cfg.BRAM[k]
		}
	}
	for _, each := range tosave {
		if each == nil {
			continue
		}
		each.Simfile.Enabled = true
		if each.Ioctl.Order >= len(cfg.Ioctl.Buses) {
			fmt.Printf("mem.yaml: too many IOCTL buses for BRAM\n")
			os.Exit(1)
		}
		ioinfo := &cfg.Ioctl.Buses[each.Ioctl.Order] // fill data for ioctl_dump module
		ioinfo.Name = each.Name
		ioinfo.AW = each.Addr_width
		ioinfo.AWl = each.Data_width >> 4
		ioinfo.Amx = each.Name + "_amux"
		ioinfo.A = each.Name + "_addr"
		if each.Addr != "" {
			ioinfo.A = each.Addr
		}
		ioinfo.DW = each.Data_width
		ioinfo.Dout = each.Name + "_dout"
		ioinfo.Din = each.Din
		each.Addr = each.Name + "_amux"
		// restore
		if ioinfo.DW == 8 {
			ioinfo.We = "1'b0"
		} else {
			ioinfo.We = fmt.Sprintf("%d'd0", ioinfo.DW>>3)
		}
		if each.Ioctl.Restore {
			if each.Rw {
				ioinfo.We = each.We
				if each.We == "" {
					ioinfo.We = fmt.Sprintf("%d'd0", each.Data_width>>3)
				}
			}
			each.We = each.Name + "_wemx"
			if each.Data_width == 8 {
				each.We += "[0]"
			}
			each.Din = each.Name + "_dimx"
		}
		// size
		const block_size = 6
		dump_size += 1 << each.Addr_width
		ioinfo.Size = 1 << each.Addr_width
		ioinfo.SizekB = ioinfo.Size >> 10
		ioinfo.Blocks = ioinfo.Size >> block_size
		ioinfo.SkipBlocks = total_blocks
		total_blocks += ioinfo.Blocks
		if (ioinfo.Blocks << block_size) != ioinfo.Size {
			fmt.Printf("WARNING: there is an ioctl request in mem.yaml lower than %d bytes. This will not be restored correctly in dump2bin.sh\n", 1<<block_size)
		}
	}
	cfg.Ioctl.SkipAll = total_blocks
	if found {
		cfg.Ioctl.Dump = true
		cfg.Ioctl.DinName = "ioctl_aux" // block game module output
	} else {
		cfg.Ioctl.DinName = "ioctl_din" // let it come from game module
	}
	// fill in blank ones
	for k, _ := range cfg.Ioctl.Buses {
		each := &cfg.Ioctl.Buses[k]
		if each.DW == 0 {
			each.DW = 8
			each.Dout = "8'd0"
			each.A = "1'b0"
			each.We = "1'b0"
		}
	}
	check_ioctl_size(dump_size)
	return dump_size, nil
}

// warn if JTFRAME_IOCTL_RD is below the required one
func check_ioctl_size(dump_size int) {
	if dump_size == 0 {
		return
	}
	ioctl_rd := macros.GetInt("JTFRAME_IOCTL_RD")
	suggest := ioctl_rd < dump_size || Verbose
	if ioctl_rd < dump_size {
		suggest = true
		fmt.Printf("WARNING: JTFRAME_IOCTL_RD in macros.def is %d too short.\n", dump_size-ioctl_rd)
	}
	if suggest {
		fmt.Printf("Set:\tJTFRAME_IOCTL_RD=%d to cover for mem.yaml requirements\n", dump_size)
		fmt.Println("\tadd extra space to JTFRAME_IOCTL_RD to cover for data dumped directly from the game module.")
	}
}

const NOGFXRANGE = "0;"

func (cfg *MemConfig) fill_gfx_sort() {
	// this will not merge correctly hhvvv and hhvvvx used together, that's
	// not supported in jtframe_dwnld at the moment
	var b04, b08, b016, b016b, b016c int
	cfg.Gfx4, b04 = cfg.make_gfx("hvvv")
	cfg.Gfx8, b08 = cfg.make_gfx("hhvvv")
	cfg.Gfx16, b016 = cfg.make_gfx("hhvvvv")
	cfg.Gfx16b, b016b = cfg.make_gfx("vhhvvv")
	cfg.Gfx16c, b016c = cfg.make_gfx("hvvvv")
	cfg.Gfx8b0 = cfg.solve_bit0("gfx4/8", cfg.Gfx4, cfg.Gfx8, b04, b08)
	cfg.Gfx16b0 = cfg.solve_bit0_3("gfx16/16b/16c", cfg.Gfx16, cfg.Gfx16b, cfg.Gfx16c, b016, b016b, b016c)
}

func (cfg *MemConfig) make_gfx(match string) (string, int) {
	ranges, b0 := cfg.make_gfx_ranges(match)
	if len(ranges) == 0 {
		return NOGFXRANGE, 0
	}
	verilog_expr := cfg.join_ranges(ranges)
	return verilog_expr, b0
}

func (cfg *MemConfig) make_gfx_ranges(match string) (ranges []string, b0 int) {
	ranges = make([]string, 0)
	for k, bank := range cfg.SDRAM.Banks {
		bank_start := make([]string, 0)
		appendif(&bank_start, "JTFRAME_HEADER")
		appendif(&bank_start, fmt.Sprintf("JTFRAME_BA%d_START", k))
		for j, each := range bank.Buses {
			if each.Gfx != match && each.Gfx != (match+"x") && each.Gfx != (match+"xx") {
				continue
			}
			start_offset := make([]string, len(bank_start))
			copy(start_offset, bank_start)
			if each.Offset != "" {
				start_offset = append(start_offset, fmt.Sprintf("(%s<<1)", each.Offset))
			}
			// bit 0 should be the one containing the first H bit
			if strings.HasSuffix(each.Gfx, "x") {
				b0 = 1
			}
			if strings.HasSuffix(each.Gfx, "xx") {
				b0 = 2
			}
			new_range := ""
			if len(start_offset) > 0 {
				addr0 := fmt.Sprintf("(%s)", strings.Join(start_offset, "+"))
				new_range = fmt.Sprintf("ioctl_addr>=(%s)", addr0)
			}
			addr1 := ""
			end_offset := cfg.find_gfx_sort_end(k, j, bank.Buses, bank_start)
			if len(end_offset) > 0 {
				addr1 = strings.Join(end_offset, "+")
				new_range = fmt.Sprintf("%s && ioctl_addr<(%s)", new_range, addr1)
			}
			new_range = fmt.Sprintf("(%s) /* %s */", new_range, each.Name)
			if each.Gfx_en != "" {
				new_range = fmt.Sprintf("(%s & %s)", new_range, each.Gfx_en)
			}
			ranges = append(ranges, new_range)
		}
	}
	return ranges, b0
}

func (cfg *MemConfig) solve_bit0(msg, a, b string, a0, b0 int) int {
	if a != NOGFXRANGE && b == NOGFXRANGE {
		return a0
	}
	if a == NOGFXRANGE && b != NOGFXRANGE {
		return b0
	}
	if a == NOGFXRANGE && b == NOGFXRANGE {
		return 0
	}
	panic_msg := fmt.Sprintf("%s have different bit 0 settings. They need to share the same bit 0\nGot\t%s\n\t%s\n", msg, a, b)
	panic(panic_msg)
}

func (cfg *MemConfig) solve_bit0_3(msg, a, b, c string, a0, b0, c0 int) int {
	first := cfg.solve_bit0(msg, a, b, a0, b0)
	if c == NOGFXRANGE {
		return first
	}
	if a == NOGFXRANGE && b == NOGFXRANGE {
		return c0
	}
	if first != c0 {
		panic_msg := fmt.Sprintf("%s have different bit 0 settings. They need to share the same bit 0\nGot\t%s\n\t%s\n\t%s\n", msg, a, b, c)
		panic(panic_msg)
	}
	return first
}

func appendif(ss *[]string, mac string) {
	if macros.IsSet(mac) {
		*ss = append(*ss, "`"+mac)
	}
}

// bank_start is the download address of the bank: bus offsets are relative to it
func (cfg *MemConfig) find_gfx_sort_end(bank, bus int, Buses []SDRAMBus, bank_start []string) (end_offset []string) {
	if bus+1 == len(Buses) || Buses[bus].Gfx_en != "" {
		return cfg.set_gfx_sort_end_at_next_bank(bank)
	} else {
		return cfg.set_gfx_sort_end_at_next_bus(bank, bus, Buses, bank_start)
	}
}

func (cfg *MemConfig) set_gfx_sort_end_at_next_bank(bank int) (end_offset []string) {
	end_offset = make([]string, 0)
	if macros.IsSet(fmt.Sprintf("JTFRAME_BA%d_START", bank+1)) { // is there another bank
		appendif(&end_offset, "JTFRAME_HEADER")
		end_offset = append(end_offset, fmt.Sprintf("`JTFRAME_BA%d_START", bank+1))
	} else if macros.IsSet("JTFRAME_PROM_START") {
		appendif(&end_offset, "JTFRAME_HEADER")
		end_offset = append(end_offset, "JTFRAME_PROM_START")
	}
	return end_offset
}

func (cfg *MemConfig) set_gfx_sort_end_at_next_bus(bank, bus int, Buses []SDRAMBus, bank_start []string) (end_offset []string) {
	end_offset = make([]string, 0)
	if Buses[bus+1].Offset == "" {
		msg, _ := fmt.Printf("Error: missing offset of bus entry %s (bank %d)\nYou need to define it as the previous entry has gfx_sort definition", Buses[bus+1].Name, bank)
		panic(msg)
	}
	// the next bus starts at its offset from the bank start, not from this bus
	end_offset = append(end_offset, bank_start...)
	end_offset = append(end_offset, fmt.Sprintf("(%s<<1)", Buses[bus+1].Offset))
	return end_offset
}

func (cfg *MemConfig) join_ranges(ranges []string) (verilog string) {
	verilog = strings.Join(ranges, "||\n    ")
	verilog += ";"
	return verilog
}
