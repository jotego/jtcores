/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package sdram

import (
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
	"jotego/jtframe/mem"
	"jotego/jtframe/mra"
)

type RunOptions struct {
	Verbose  bool
	ApplySim bool
	Target   string
	Undef    []string
}

// sdram_run holds the options of one conversion
type sdram_run struct {
	RunOptions
}

func RunWithOptions(args []string, opts RunOptions) error {
	r := &sdram_run{opts}
	if opts.Target == "" {
		opts.Target = "mister"
	}
	var game string
	if len(args) != 0 {
		game = args[0]
	} else {
		var err error
		game, err = derive_game_from_wd()
		if err != nil {
			return err
		}
	}
	if err := validate_wd(); err != nil {
		return err
	}
	core, err := derive_core_from_wd()
	if err != nil {
		return err
	}
	if err := macros.MakeMacrosWithout(core, opts.Target, opts.Undef); err != nil {
		return err
	}
	mem_cfg, err := parse_mem_config(core)
	if err != nil {
		return err
	}
	if err := r.extract_sdram(mem_cfg, core, game); err != nil {
		return err
	}
	if opts.ApplySim {
		if err := r.apply_sim_files(mem_cfg); err != nil {
			return err
		}
	}
	if err := make_symlink(mem_cfg, game); err != nil {
		return err
	}
	return nil
}

func derive_game_from_wd() (string, error) {
	wd, err := os.Getwd()
	if err != nil {
		return "", err
	}
	game := filepath.Base(wd)
	if game == "game" {
		return "", fmt.Errorf("Cannot derive ROM set name from current folder. Use jtutil sdram <game> instead.")
	}
	return game, nil
}

func validate_wd() error {
	wd, err := os.Getwd()
	if err != nil {
		return err
	}
	wd = filepath.Join(wd, "..")
	if filepath.Base(wd) != "ver" {
		return fmt.Errorf("jtutil sdram must be called from a ver/game folder")
	}
	return nil
}

func derive_core_from_wd() (string, error) {
	wd, err := os.Getwd()
	if err != nil {
		return "", err
	}
	core := filepath.Base(filepath.Join(wd, "../.."))
	core_path := common.CorePath(core)
	info, err := os.Stat(core_path)
	if err != nil {
		return "", fmt.Errorf("core folder not found at %s: %w", core_path, err)
	}
	if !info.IsDir() {
		return "", fmt.Errorf("core path is not a directory: %s", core_path)
	}
	return core, nil
}

func swap_bytes(rom []byte, start int) {
	for k := start; k < len(rom); k += 2 {
		aux := rom[k]
		rom[k] = rom[k+1]
		rom[k+1] = aux
	}
}

func read_rom(game string) ([]byte, error) {
	rom, err := os.ReadFile(common.MakeJTpath("rom", game+".rom"))
	if err != nil {
		return nil, err
	}
	if (len(rom) & 1) != 0 {
		return nil, fmt.Errorf("The ROM length must be even")
	}
	return rom, nil
}

func (r *sdram_run) extract_sdram(mem_cfg *mem.MemConfig, core, game string) error {
	rom, err := read_rom(game)
	if err != nil {
		return err
	}
	if mem_cfg.Download.Pre_addr || mem_cfg.Download.Post_addr || mem_cfg.Download.Post_data {
		return fmt.Errorf("jtutil sdram does not support download address/data transforms (pre_addr/post_addr/post_data) in mem.yaml")
	}
	mra_cfg, err := mra.ParseTomlFile(core)
	if err != nil {
		return err
	}
	reg_cnt := len(mra_cfg.Header.Offset.Regions)
	hinfo := mra_cfg.Header.Offset
	if err = mem_cfg.MakeRegionMap(hinfo.Regions); err != nil {
		return err
	}
	if mem_cfg.Region_map.Enabled {
		return r.extract_mapped(mem_cfg, hinfo, rom)
	}
	offsets, reg, err := r.bank_offset(reg_cnt, hinfo, rom)
	if err != nil {
		return err
	}
	if err = r.apply_gfx_sort(mem_cfg, game, rom, offsets, mra_cfg.Header.Registers); err != nil {
		return err
	}
	if err = r.dump_bram_roms(mem_cfg, rom, offsets); err != nil {
		return err
	}
	// Swap the bytes so sdram.bin files get written correctly as 16-bit words.
	swap_bytes(rom, 0)
	header := macros.GetInt("JTFRAME_HEADER")
	bank_fill := sdram_bank_size()
	max_bank_count := 4
	prom_idx := 4
	if macros.IsSet("JTFRAME_SDRAM_XL") {
		max_bank_count = 8
		prom_idx = 8
	}
	bank_count := sdram_dump_bank_count(mem_cfg, offsets, max_bank_count, prom_idx)
	prom_start := prom_end_offset(offsets, prom_idx, len(rom))
	nx_start := header
	for bank := range bank_count {
		nx := bank_end_offset(bank, bank_count, offsets, prom_start)
		name := sdram_bank_name(bank)
		nx_start, err = r.dump(name, rom, nx_start, nx, prom_start, bank_fill)
		if err != nil {
			return fmt.Errorf("%w for bank %d", err, bank)
		}
		if nx_start < 0 {
			remove_stale_banks(bank + 1)
			return nil
		}
	}
	// Extra regions (read with prom_we set).
	if len(reg) > prom_idx {
		// Undo the swap needed for the SDRAM part of the ROM file.
		swap_bytes(rom, offsets[prom_idx])
	}
	for k := prom_idx; k < len(reg); k++ {
		nx := 0
		if k+1 < len(reg) {
			nx = offsets[k+1]
		}
		if _, err = r.dump(reg[k], rom, offsets[k], nx, len(rom), 0); err != nil {
			return err
		}
	}
	return nil
}

// dumpBRAMROMs writes the SIMFILE of every BRAM with rom.offset, as
// jtframe_bram_rom loads it: <name>.bin for 8-bit data, <name>_lo.bin and
// <name>_hi.bin for 16-bit data. rom.offset is {prog_ba,prog_addr} of the
// download, with prog_addr counting 16-bit words. rom must not be byte-swapped
func (r *sdram_run) dump_bram_roms(cfg *mem.MemConfig, rom []byte, offsets []int) error {
	symbols := mem.ParamSymbols(cfg.Params)
	ba_lsb := 22
	if macros.IsSet("JTFRAME_SDRAM_XL") {
		ba_lsb = 24
	} else if macros.IsSet("JTFRAME_SDRAM_LARGE") {
		ba_lsb = 23
	}
	header := macros.GetInt("JTFRAME_HEADER")
	for _, bram := range cfg.BRAM {
		if strings.TrimSpace(bram.ROM.Offset) == "" {
			continue
		}
		if bram.Data_width != 8 && bram.Data_width != 16 {
			return fmt.Errorf("BRAM ROM %s: data_width must be 8 or 16", bram.Name)
		}
		value, err := eval_offset(bram.ROM.Offset, symbols)
		if err != nil {
			return fmt.Errorf("BRAM ROM %s: %w", bram.Name, err)
		}
		bank := value >> ba_lsb
		start := header
		if bank > 0 {
			if bank >= len(offsets) {
				return fmt.Errorf("BRAM ROM %s: bank %d has no start offset", bram.Name, bank)
			}
			start = offsets[bank]
		}
		start += (value & ((1 << ba_lsb) - 1)) << 1
		data := make([]byte, 1<<bram.Addr_width)
		if start < len(rom) {
			copy(data, rom[start:])
		}
		if bram.Data_width == 8 {
			if err := os.WriteFile(bram.Name+".bin", data, 0664); err != nil {
				return err
			}
		} else {
			lo := make([]byte, len(data)>>1)
			hi := make([]byte, len(data)>>1)
			for k := range lo {
				lo[k] = data[k<<1]
				hi[k] = data[k<<1|1]
			}
			if err := os.WriteFile(bram.Name+"_lo.bin", lo, 0664); err != nil {
				return err
			}
			if err := os.WriteFile(bram.Name+"_hi.bin", hi, 0664); err != nil {
				return err
			}
		}
		if r.Verbose {
			fmt.Printf("BRAM ROM %-10s from ROM file offset %X, %X bytes\n", bram.Name, start, len(data))
		}
	}
	return nil
}

func bank_end_offset(bank, bank_count int, offsets []int, prom_start int) int {
	if bank+1 < bank_count && bank+1 < len(offsets) && offsets[bank+1] < prom_start {
		return offsets[bank+1]
	}
	return prom_start
}

func prom_end_offset(offsets []int, prom_idx, rom_len int) int {
	if prom_idx >= len(offsets) {
		return rom_len
	}
	prom_start := offsets[prom_idx]
	if prom_start > rom_len {
		fmt.Printf("WARNING: JTFRAME_PROM_START ($%X) is beyond ROM end ($%X); using ROM end as PROM boundary\n", prom_start, rom_len)
		return rom_len
	}
	return prom_start
}

func sdram_dump_bank_count(cfg *mem.MemConfig, offsets []int, max_bank_count, prom_idx int) int {
	if len(cfg.SDRAM.Banks) > 0 {
		return clamp_bank_count(len(cfg.SDRAM.Banks), max_bank_count)
	}
	if len(cfg.SDRAM.Cache_lanes) == 0 {
		return 0
	}
	count := min(len(offsets), prom_idx)
	for _, line := range cfg.SDRAM.Cache_lanes {
		if line.At.Defined {
			lane_bank := line.At.Chip*4 + line.At.Bank + 1
			if lane_bank > count {
				count = lane_bank
			}
		} else if max_bank_count > count {
			count = max_bank_count
		}
	}
	return clamp_bank_count(count, max_bank_count)
}

func clamp_bank_count(count, max_bank_count int) int {
	if count > max_bank_count {
		return max_bank_count
	}
	if count < 0 {
		return 0
	}
	return count
}

func sdram_bank_name(bank int) string {
	if bank < 4 {
		return fmt.Sprintf("sdram_bank%d.bin", bank)
	}
	return fmt.Sprintf("sdram2_bank%d.bin", bank-4)
}

func remove_stale_banks(first int) {
	limit := 4
	if macros.IsSet("JTFRAME_SDRAM_XL") {
		limit = 8
	}
	for bank := first; bank < limit; bank++ {
		os.Remove(sdram_bank_name(bank))
	}
}

type sim_file_entry struct {
	kind       string
	name       string
	path       string
	bank       int
	chip       int
	offset     int
	length     int
	data_width int
	big_endian bool
}

func (r *sdram_run) apply_sim_files(cfg *mem.MemConfig) error {
	all, err := collect_sim_files(cfg)
	if err != nil {
		return err
	}
	for _, each := range all {
		if err := r.apply_sim_file(each); err != nil {
			return err
		}
	}
	return nil
}

func collect_sim_files(cfg *mem.MemConfig) ([]sim_file_entry, error) {
	symbols := mem.ParamSymbols(cfg.Params)
	all := make([]sim_file_entry, 0)
	for bank_idx, bank := range cfg.SDRAM.Banks {
		for _, bus := range bank.Buses {
			entry, ok, err := make_bus_sim_file_entry(symbols, bank_idx, bus)
			if err != nil {
				return nil, err
			}
			if ok {
				all = append(all, entry)
			}
		}
	}
	for _, line := range cfg.SDRAM.Cache_lanes {
		entry, ok, err := make_cache_lane_sim_file_entry(symbols, line)
		if err != nil {
			return nil, err
		}
		if ok {
			all = append(all, entry)
		}
	}
	return all, nil
}

func make_bus_sim_file_entry(symbols map[string]string, bank_idx int, bus mem.SDRAMBus) (sim_file_entry, bool, error) {
	simfile := strings.TrimSpace(bus.Simfile.Name)
	if simfile == "" {
		return sim_file_entry{}, false, nil
	}
	sim_data_width, err := mem.ResolveSimfileDataWidth("bus", bus.Name, bus.Data_width, bus.Simfile.Big_endian)
	if err != nil {
		return sim_file_entry{}, false, err
	}
	if bus.Addr_width < 0 || bus.Addr_width >= strconv.IntSize {
		return sim_file_entry{}, false, fmt.Errorf("invalid addr_width %d for bus %s", bus.Addr_width, bus.Name)
	}
	offset, err := resolve_sim_offset(symbols, bus.Offset, "bus", bus.Name)
	if err != nil {
		return sim_file_entry{}, false, err
	}
	length := 1 << bus.Addr_width
	if err := validate_sim_bounds(bank_idx, offset, length, "bus", bus.Name); err != nil {
		return sim_file_entry{}, false, err
	}
	return sim_file_entry{
		kind:       "bus",
		name:       bus.Name,
		path:       simfile,
		bank:       bank_idx,
		offset:     offset,
		length:     length,
		data_width: sim_data_width,
		big_endian: bus.Simfile.Big_endian,
	}, true, nil
}

func make_cache_lane_sim_file_entry(symbols map[string]string, line mem.SDRAMCacheLine) (sim_file_entry, bool, error) {
	simfile := strings.TrimSpace(line.Simfile.Name)
	if simfile == "" {
		return sim_file_entry{}, false, nil
	}
	sim_data_width, err := mem.ResolveSimfileDataWidth("cache-lane", line.Name, line.Data_width, line.Simfile.Big_endian)
	if err != nil {
		return sim_file_entry{}, false, err
	}
	offset, err := resolve_sim_offset(symbols, line.At.Offset, "cache-lane", line.Name)
	if err != nil {
		return sim_file_entry{}, false, err
	}
	length, err := mem.ParseSize(line.At.Length)
	if err != nil {
		return sim_file_entry{}, false, fmt.Errorf("invalid length for cache-lane %s: %w", line.Name, err)
	}
	if err := validate_sim_bounds_chip(line.At.Bank, line.At.Chip, offset, length, "cache-lane", line.Name); err != nil {
		return sim_file_entry{}, false, err
	}
	return sim_file_entry{
		kind:       "cache-lane",
		name:       line.Name,
		path:       simfile,
		bank:       line.At.Bank,
		chip:       line.At.Chip,
		offset:     offset,
		length:     length,
		data_width: sim_data_width,
		big_endian: line.Simfile.Big_endian,
	}, true, nil
}

// eval_offset evaluates a mem.yaml offset expression, in 16-bit words
func eval_offset(expr string, symbols map[string]string) (int, error) {
	value, err := macros.EvalWith(expr, symbols)
	return int(value), err
}

func resolve_sim_offset(symbols map[string]string, text, kind, name string) (int, error) {
	text = strings.TrimSpace(text)
	if text == "" {
		return 0, nil
	}
	offset_words, err := eval_offset(text, symbols)
	if err != nil {
		return 0, fmt.Errorf("cannot evaluate offset for %s %s: %w", kind, name, err)
	}
	if offset_words < 0 {
		return 0, fmt.Errorf("negative offset for %s %s: %d", kind, name, offset_words)
	}
	return offset_words << 1, nil
}

func validate_sim_bounds(bank, offset, length int, kind, name string) error {
	return validate_sim_bounds_chip(bank, 0, offset, length, kind, name)
}

func validate_sim_bounds_chip(bank, chip, offset, length int, kind, name string) error {
	bank_size := sdram_bank_size()
	if bank < 0 || bank > 3 {
		return fmt.Errorf("%s %s targets invalid SDRAM bank %d", kind, name, bank)
	}
	if chip != 0 && !macros.IsSet("JTFRAME_SDRAM_XL") {
		return fmt.Errorf("%s %s targets SDRAM chip %d, but JTFRAME_SDRAM_XL is not set", kind, name, chip)
	}
	if chip < 0 || chip > 1 {
		return fmt.Errorf("%s %s targets invalid SDRAM chip %d", kind, name, chip)
	}
	if offset < 0 || length < 0 {
		return fmt.Errorf("%s %s uses invalid offset/length", kind, name)
	}
	if offset+length > bank_size {
		return fmt.Errorf("%s %s exceeds bank %d size (%d + %d > %d)", kind, name, bank, offset, length, bank_size)
	}
	return nil
}

func (r *sdram_run) apply_sim_file(each sim_file_entry) (err error) {
	data, err := os.ReadFile(each.path)
	if err != nil {
		return fmt.Errorf("cannot read simfile %s for %s %s: %w", each.path, each.kind, each.name, err)
	}
	if len(data) != each.length {
		return fmt.Errorf("simfile %s for %s %s must be %d bytes but is %d", each.path, each.kind, each.name, each.length, len(data))
	}
	byte_swapped := false
	if byte_swapped, err = swap_sim_file_data(data, each.data_width, each.big_endian); err != nil {
		return fmt.Errorf("cannot prepare simfile %s for %s %s: %w", each.path, each.kind, each.name, err)
	}
	name := sdram_bank_name(each.chip*4 + each.bank)
	bank_data, err := read_bank_file(name)
	if err != nil {
		return err
	}
	copy(bank_data[each.offset:each.offset+each.length], data)
	if err := os.WriteFile(name, bank_data, 0664); err != nil {
		return err
	}
	if r.Verbose {
		fmt.Printf("Applied simfile %-16s to chip=%d bank=%d offset=%X length=%X", each.path, each.chip, each.bank, each.offset, each.length)
		if byte_swapped {
			fmt.Printf(" (bytes swapped)")
		}
		fmt.Printf("\n")
	}
	return nil
}

func swap_sim_file_data(data []byte, data_width int, big_endian bool) (bool, error) {
	if !big_endian {
		return false, nil
	}
	word_bytes := data_width >> 3
	if word_bytes <= 1 {
		return false, fmt.Errorf("simfile.big_endian requires 16-bit or 32-bit data width")
	}
	if (len(data) % word_bytes) != 0 {
		return false, fmt.Errorf("file length %d is not divisible by %d-byte words", len(data), word_bytes)
	}
	for k := 0; k < len(data); k += word_bytes {
		for a, b := k, k+word_bytes-1; a < b; a, b = a+1, b-1 {
			data[a], data[b] = data[b], data[a]
		}
	}
	return true, nil
}

func read_bank_file(name string) ([]byte, error) {
	bank_size := sdram_bank_size()
	data, err := os.ReadFile(name)
	if err != nil {
		if os.IsNotExist(err) {
			return make([]byte, bank_size), nil
		}
		return nil, err
	}
	if len(data) != bank_size {
		return nil, fmt.Errorf("%s must be %d bytes but is %d", name, bank_size, len(data))
	}
	return data, nil
}

func sdram_bank_size() int {
	const (
		eight_mb   = 8 * 1024 * 1024
		sixteen_mb = 2 * eight_mb
	)
	if macros.IsSet("JTFRAME_SDRAM_LARGE") || macros.IsSet("JTFRAME_SDRAM_XL") {
		return sixteen_mb
	}
	return eight_mb
}

func (r *sdram_run) bank_offset(reg_cnt int, hinfo mra.HeaderOffset, rom []byte) ([]int, []string, error) {
	header := macros.GetInt("JTFRAME_HEADER")
	if reg_cnt < 5 {
		reg_cnt = 5
	}
	offsets := make([]int, reg_cnt)
	// Default values from macros (if defined).
	offsets[1] = macros.GetInt("JTFRAME_BA1_START") + header
	offsets[2] = macros.GetInt("JTFRAME_BA2_START") + header
	offsets[3] = macros.GetInt("JTFRAME_BA3_START") + header
	offsets[4] = macros.GetInt("JTFRAME_PROM_START") + header
	for k := range offsets {
		if offsets[k] <= header {
			offsets[k] = len(rom)
		}
	}
	// Final values from header (if defined).
	for k := len(hinfo.Regions) - 1; k >= 1; k-- {
		name := hinfo.Regions[k]
		pos, e := header_word(rom, hinfo.Start+(k<<1), hinfo.Reverse, name)
		if e != nil {
			return nil, nil, e
		}
		absent, e := optional_region_absent(hinfo, name, pos, len(rom)-header)
		if e != nil {
			return nil, nil, e
		}
		if absent {
			offsets[k] = len(rom)
			if k+1 < len(hinfo.Regions) {
				offsets[k] = offsets[k+1]
			}
			continue
		}
		pos <<= hinfo.Bits
		if pos+header > len(rom) {
			return nil, nil, fmt.Errorf("wrong header: computed offset %X for %s exceeds ROM length %X", pos+header, hinfo.Regions[k], len(rom))
		}
		offsets[k] = pos + header
		if r.Verbose {
			fmt.Printf("%-4d %-20s %X\n", k, hinfo.Regions[k], offsets[k])
		}
	}
	if r.Verbose {
		fmt.Println("Offsets")
		for k := 1; k < len(offsets); k++ {
			fmt.Printf("%d %X\n", k, offsets[k])
		}
		fmt.Println()
	}
	return offsets, hinfo.Regions, nil
}

func optional_region_absent(hinfo mra.HeaderOffset, name string, word, payload_size int) (bool, error) {
	if word != 0xffff || !slices.Contains(hinfo.Optional, name) {
		return false, nil
	}
	if payload_size > hinfo.AbsentThreshold() {
		return false, fmt.Errorf("ROM payload 0x%X reaches absent region %s at 0x%X", payload_size, name, hinfo.AbsentThreshold())
	}
	return true, nil
}

// 16-bit start of a header table entry
func header_word(rom []byte, idx int, reverse bool, name string) (int, error) {
	if idx+1 >= len(rom) {
		return 0, fmt.Errorf("wrong header: offset index %d for %s is outside ROM length %X", idx, name, len(rom))
	}
	if reverse {
		return int(rom[idx+1])<<8 | int(rom[idx]), nil
	}
	return int(rom[idx])<<8 | int(rom[idx+1]), nil
}

func parse_mem_config(core string) (*mem.MemConfig, error) {
	var cfg mem.MemConfig
	if err := mem.ParseFile(core, "mem.yaml", &cfg); err != nil {
		return nil, fmt.Errorf("cannot parse mem.yaml: %w", err)
	}
	return &cfg, nil
}

func (r *sdram_run) apply_gfx_sort(cfg *mem.MemConfig, game string, rom []byte, offsets []int, regs []mra.HeaderReg) error {
	if len(cfg.SDRAM.Banks) == 0 {
		return nil
	}
	symbols := mem.ParamSymbols(cfg.Params)
	for bankIdx := 0; bankIdx < len(cfg.SDRAM.Banks) && bankIdx < 4; bankIdx++ {
		bank_start, bank_end := bank_bounds(bankIdx, offsets, len(rom))
		if bank_end <= bank_start {
			continue
		}
		buses := cfg.SDRAM.Banks[bankIdx].Buses
		for bus_idx, bus := range buses {
			gfx := strings.TrimSpace(bus.Gfx)
			if gfx == "" {
				continue
			}
			if strings.TrimSpace(bus.Gfx_en) != "" {
				if !should_apply_gfx_en(bus.Gfx_en, game, rom, regs) {
					if r.Verbose {
						fmt.Printf("Skipping conditional gfx_sort %-8s on bus=%s (gfx_sort_en=%s)\n", gfx, bus.Name, bus.Gfx_en)
					}
					continue
				}
			}
			bus_start := bank_start
			if strings.TrimSpace(bus.Offset) != "" {
				offsetWords, err := eval_offset(bus.Offset, symbols)
				if err != nil {
					return fmt.Errorf("cannot evaluate offset for bus %s in bank %d: %w", bus.Name, bankIdx, err)
				}
				if offsetWords < 0 {
					return fmt.Errorf("negative offset for bus %s in bank %d: %d", bus.Name, bankIdx, offsetWords)
				}
				bus_start += offsetWords << 1
			}
			if bus_start >= bank_end {
				continue
			}
			if bus.Addr_width < 0 || bus.Addr_width >= strconv.IntSize {
				return fmt.Errorf("invalid addr_width %d for bus %s", bus.Addr_width, bus.Name)
			}
			size := 1 << bus.Addr_width
			if size <= 0 {
				return fmt.Errorf("invalid addr_width %d for bus %s", bus.Addr_width, bus.Name)
			}
			bus_end := bus_start + size
			if bus_end > bank_end || bus_end < bus_start {
				bus_end = bank_end
			}
			if bus_idx+1 < len(buses) && strings.TrimSpace(bus.Gfx_en) == "" {
				next_offset_text := strings.TrimSpace(buses[bus_idx+1].Offset)
				if next_offset_text != "" {
					next_offset_words, err := eval_offset(next_offset_text, symbols)
					if err != nil {
						return fmt.Errorf("cannot evaluate next offset for bus %s in bank %d: %w", buses[bus_idx+1].Name, bankIdx, err)
					}
					next_start := bank_start + (next_offset_words << 1)
					if next_start >= bus_start && next_start < bus_end {
						bus_end = next_start
					}
				}
			}
			if err := apply_gfx_sort_range(rom, bus_start, bus_end, gfx); err != nil {
				return fmt.Errorf("cannot apply gfx_sort %s on bus %s in bank %d: %w", gfx, bus.Name, bankIdx, err)
			}
			if r.Verbose {
				fmt.Printf("Applied gfx_sort %-8s to bank=%d bus=%s range=%X-%X\n", gfx, bankIdx, bus.Name, bus_start, bus_end)
			}
		}
	}
	return nil
}

func should_apply_gfx_en(expr, game string, rom []byte, regs []mra.HeaderReg) bool {
	name := strings.TrimSpace(strings.ToLower(expr))
	if name == "" {
		return true
	}
	if value, ok := header_register_value(name, rom, regs); ok {
		return value != 0
	}
	g := strings.ToLower(game)
	if after, ok := strings.CutPrefix(name, "not_"); ok {
		term := after
		return !strings.Contains(g, term)
	}
	return strings.Contains(g, name)
}

func header_register_value(name string, rom []byte, regs []mra.HeaderReg) (int, bool) {
	for k := range regs {
		if strings.ToLower(strings.TrimSpace(regs[k].Name)) != name {
			continue
		}
		value, err := regs[k].Read(rom)
		return value, err == nil
	}
	return 0, false
}

func bank_bounds(bankIdx int, offsets []int, rom_len int) (int, int) {
	header := macros.GetInt("JTFRAME_HEADER")
	start := header
	switch bankIdx {
	case 1:
		start = offsets[1]
	case 2:
		start = offsets[2]
	case 3:
		start = offsets[3]
	}
	end := rom_len
	switch bankIdx {
	case 0:
		end = offsets[1]
	case 1:
		end = offsets[2]
	case 2:
		end = offsets[3]
	case 3:
		end = offsets[4]
	}
	if start < 0 {
		start = 0
	}
	if end < 0 {
		end = 0
	}
	if start > rom_len {
		start = rom_len
	}
	if end > rom_len {
		end = rom_len
	}
	return start, end
}

func apply_gfx_sort_range(rom []byte, start, end int, pattern string) error {
	if start < 0 || end < start || end > len(rom) {
		return fmt.Errorf("invalid range %d:%d for ROM len %d", start, end, len(rom))
	}
	gfx, err := parse_gfx_pattern(pattern)
	if err != nil {
		return err
	}
	section := make([]byte, end-start)
	copy(section, rom[start:end])
	sorted := make([]byte, len(section))
	header := macros.GetInt("JTFRAME_HEADER")
	for src_idx := range section {
		src_abs := start + src_idx
		src_no_hdr := src_abs - header
		dst_no_hdr := remap_address_bits(src_no_hdr, gfx)
		dst_abs := dst_no_hdr + header
		dst_idx := dst_abs - start
		if dst_idx < 0 || dst_idx >= len(section) {
			return fmt.Errorf("mapped index %d outside range of %d", dst_idx, len(section))
		}
		sorted[dst_idx] = section[src_idx]
	}
	copy(rom[start:end], sorted)
	return nil
}

type gfx_pattern struct {
	mode string
	b0   int
}

func parse_gfx_pattern(pattern string) (gfx_pattern, error) {
	pattern = strings.TrimSpace(pattern)
	if pattern == "" {
		return gfx_pattern{}, nil
	}
	b0 := 0
	for strings.HasSuffix(pattern, "x") {
		b0++
		pattern = strings.TrimSuffix(pattern, "x")
	}
	switch pattern {
	case "hvvv":
		return gfx_pattern{mode: "gfx4", b0: b0}, nil
	case "hvvvv":
		return gfx_pattern{mode: "gfx16c", b0: b0}, nil
	case "hhvvv":
		return gfx_pattern{mode: "gfx8", b0: b0}, nil
	case "hhvvvv":
		return gfx_pattern{mode: "gfx16", b0: b0}, nil
	case "vhhvvv":
		return gfx_pattern{mode: "gfx16b", b0: b0}, nil
	default:
		return gfx_pattern{}, fmt.Errorf("unsupported gfx_sort pattern %q", pattern)
	}
}

func remap_address_bits(addr int, gfx gfx_pattern) int {
	if gfx.mode == "" {
		return addr
	}
	b0 := gfx.b0
	switch gfx.mode {
	case "gfx4":
		return remap_bits(addr, b0, []int{3, 0, 1, 2})
	case "gfx16c":
		return remap_bits(addr, b0, []int{4, 0, 1, 2, 3})
	case "gfx8":
		return remap_bits(addr, b0, []int{3, 4, 0, 1, 2})
	case "gfx16":
		return remap_bits(addr, b0, []int{4, 5, 0, 1, 2, 3})
	case "gfx16b":
		return remap_bits(addr, b0, []int{3, 4, 0, 1, 2, 5})
	default:
		return addr
	}
}

func remap_bits(addr, b0 int, dst_to_src []int) int {
	max_bit := b0 + len(dst_to_src)
	if max_bit >= strconv.IntSize {
		return addr
	}
	mask := ((1 << len(dst_to_src)) - 1) << b0
	out := addr & ^mask
	for dst_offset, src_offset := range dst_to_src {
		if ((addr >> (b0 + src_offset)) & 1) != 0 {
			out |= 1 << (b0 + dst_offset)
		}
	}
	return out
}

func (r *sdram_run) dump(name string, rom []byte, p0, p1, lim, fill int) (int, error) {
	if r.Verbose {
		fmt.Printf("%10s p0=%08X p1=%08X lim=%08X fill=%08X\n", name, p0, p1, lim, fill)
	}
	if p1 <= 0 {
		p1 = lim
	}
	if r.Verbose {
		fmt.Printf("%s %X -> %X\n", name, p0, p1)
	}
	if p1 < p0 {
		return 0, fmt.Errorf("start offset was beyond end offset")
	}
	if p1 <= 0 {
		return p0, nil
	}
	if p1 > len(rom) {
		return 0, fmt.Errorf("ROM file is too short to produce file: $%X > $%X", p1, len(rom))
	}
	if p1 == p0 && fill == 0 {
		err := os.Remove(name)
		if err != nil && !os.IsNotExist(err) {
			return 0, err
		}
		if err == nil {
			fmt.Println("Removed file", name)
		} else {
			fmt.Println("Warning: empty region file does not exist", name)
		}
		return p1, nil
	}
	if err := os.WriteFile(name, rom[p0:p1], 0664); err != nil {
		return 0, err
	}
	// Complement up to the SDRAM bank size.
	sz := p1 - p0
	if sz >= fill {
		return p1, nil
	}
	f, err := os.OpenFile(name, os.O_APPEND|os.O_WRONLY, 0664)
	if err != nil {
		return 0, err
	}
	defer f.Close()
	blank := make([]byte, fill-sz)
	_, err = f.Write(blank)
	if err != nil {
		return 0, err
	}
	if r.Verbose {
		fmt.Printf("%s done. Next starts at %x\n", name, p1)
	}
	return p1, nil
}

func make_symlink(mem_cfg *mem.MemConfig, game string) error {
	// Link ROM files.
	src := common.MakeJTpath("rom", game+".rom")
	os.Remove("rom.bin")
	if err := os.Symlink(src, "rom.bin"); err != nil {
		return err
	}
	// Link NVRAM files.
	src = common.MakeJTpath("rom", strings.ToUpper(game+".RAM"))
	f, err := os.Open(src)
	if err != nil {
		return nil // No RAM file.
	}
	defer f.Close()
	if err := link_file("nvram.bin", src); err != nil {
		return err
	}
	for _, bram := range mem_cfg.BRAM {
		if bram.Ioctl.Restore && bram.Name != "" {
			if err := link_file(bram.Name+".bin", src); err != nil {
				return err
			}
		}
	}
	return nil
}

func link_file(dst, src string) error {
	os.Remove(dst)
	return os.Symlink(src, dst)
}
