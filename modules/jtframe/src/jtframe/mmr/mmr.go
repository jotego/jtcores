/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mmr

import (
	"bytes"
	"fmt"
	"jotego/jtframe/common"
	"math"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"text/template"

	"github.com/Masterminds/sprig/v3" // more template functions
)

type mmr_gen struct {
	cfg                []MMRdef
	converted          []string
	corename, hdl_path string
	bits               []int // location of bits used
}

type mmr_entry struct {
	Include MMRInclude `yaml:"include"`
	MMRdef  `yaml:",inline"`
}

type MMRInclude struct {
	Core string
	Name any `yaml:"name"`
}

type MMRdef struct {
	Name         string
	Size         int
	Regs         []Register
	Read_only    bool
	No_core_name bool `yaml:"no_core_name"`
	Dw           int
	// Added by jtframe
	AMSB   int    `yaml:"-"`
	Module string `yaml:"-"`
	Seq    []int  `yaml:"-"`
}

type Register struct {
	Name, Desc string
	Dw         int
	At         string
	Event      string
	// Added by jtframe
	Chunks    []Chunk `yaml:"-"`
	EventCond string  `yaml:"-"`
}

type Chunk struct {
	Byte, Msb, Lsb int
}

const (
	event_none  = "none"
	event_write = "write"
	event_any   = "any"
	event_one   = "one"
	event_zero  = "zero"
)

type checker interface {
	check(bytenum, lsb, msb int) error
}

func GetMMRPath(name string, module bool) (mmrpath string) {
	return filepath.Join(get_root(module), name, "cfg", "mmr.yaml")
}

func Generate(corename string, module bool) (e error) {
	fname := GetMMRPath(corename, module)
	buf, e := os.ReadFile(fname)
	if e != nil {
		return e
	}
	var mmr = mmr_gen{
		corename: corename,
		hdl_path: filepath.Join(get_root(module), corename, "hdl"),
	}
	var entries []mmr_entry
	e = common.UnmarshalYAML(buf, &entries)
	if e != nil {
		return e
	}
	mmr.cfg, e = mmr.expand(entries, map[string]bool{})
	if e != nil {
		return e
	}
	if e = sanity_check(mmr.cfg); e != nil {
		return e
	}
	e = mmr.generate()
	if e != nil {
		return e
	}
	e = mmr.dump_all()
	return e
}

func get_root(module bool) string {
	if module {
		return os.Getenv("MODULES")
	}
	return common.CoresDir()
}

func (mmr *mmr_gen) expand(entries []mmr_entry, includes map[string]bool) (cfg []MMRdef, e error) {
	if includes[mmr.corename] {
		return nil, fmt.Errorf("Error: mmr include recursion detected for core %s", mmr.corename)
	}
	includes[mmr.corename] = true
	defer delete(includes, mmr.corename)

	for _, entry := range entries {
		if entry.Include.Core != "" {
			imported, e := mmr.loadImported(entry.Include, includes)
			if e != nil {
				return nil, e
			}
			cfg = append(cfg, imported...)
			continue
		}
		if entry.MMRdef.Name != "" {
			cfg = append(cfg, entry.MMRdef)
			continue
		}
	}
	return cfg, nil
}

func (mmr *mmr_gen) loadImported(include MMRInclude, includes map[string]bool) (cfg []MMRdef, e error) {
	core := strings.TrimSpace(include.Core)
	if core == "" {
		return nil, fmt.Errorf("Error: mmr include without core")
	}
	all, e := mmr.loadImportedFromCore(core, includes)
	if e != nil {
		return nil, e
	}
	names, e := importNames(include.Name)
	if e != nil {
		return nil, fmt.Errorf("Error: invalid mmr import name from %q: %w", core, e)
	}
	if len(names) == 0 {
		return all, nil
	}
	return mmr.selectImportedFrom(core, all, names)
}

func (mmr *mmr_gen) loadImportedFromCore(core string, includes map[string]bool) (cfg []MMRdef, e error) {
	mmr_path := GetMMRPath(core, false)
	buf, e := os.ReadFile(mmr_path)
	if e != nil {
		return nil, fmt.Errorf("Error: cannot read mmr from %q: %w", core, e)
	}

	var entries []mmr_entry
	if e = common.UnmarshalYAML(buf, &entries); e != nil {
		return nil, fmt.Errorf("Error: cannot parse mmr from %q: %w", core, e)
	}
	imported := mmr_gen{
		corename: core,
	}
	return imported.expand(entries, includes)
}

func (mmr *mmr_gen) selectImportedFrom(core string, all []MMRdef, names []string) (cfg []MMRdef, e error) {
	pick := make(map[string]struct{}, len(names))
	for _, name := range names {
		pick[strings.TrimSpace(name)] = struct{}{}
	}
	cfg = make([]MMRdef, 0, len(all))
	for _, each := range all {
		if _, ok := pick[each.Name]; ok {
			cfg = append(cfg, each)
			delete(pick, each.Name)
		}
	}
	if len(pick) != 0 {
		missing := make([]string, 0, len(pick))
		for each := range pick {
			if each != "" {
				missing = append(missing, each)
			}
		}
		return nil, fmt.Errorf("Error: imported mmr from %q missing name(s): %s", core, strings.Join(missing, ", "))
	}
	return cfg, nil
}

func importNames(nameField any) (names []string, e error) {
	switch t := nameField.(type) {
	case nil:
		return nil, nil
	case string:
		s := strings.TrimSpace(t)
		if s == "" {
			return nil, nil
		}
		return []string{s}, nil
	case []any:
		names = make([]string, 0, len(t))
		for _, each := range t {
			s, ok := each.(string)
			if !ok {
				return nil, fmt.Errorf("unsupported mmr import name list item %T", each)
			}
			s = strings.TrimSpace(s)
			if s == "" {
				continue
			}
			names = append(names, s)
		}
		return names, nil
	default:
		return nil, fmt.Errorf("unsupported mmr import name format %T", nameField)
	}
}

func (mmr *mmr_gen) generate() (e error) {
	mmr.converted = make([]string, len(mmr.cfg))
	for k, _ := range mmr.cfg {
		mmr.bits = make([]int, 1024*8)
		if mmr.cfg[k].Dw == 0 {
			mmr.cfg[k].Dw = 8
		}
		if mmr.cfg[k].No_core_name {
			mmr.cfg[k].Module = fmt.Sprintf("jt%s_mmr", mmr.cfg[k].Name)
		} else {
			mmr.cfg[k].Module = fmt.Sprintf("jt%s_%s_mmr", mmr.corename, mmr.cfg[k].Name)
		}
		mmr.cfg[k].AMSB = int(math.Ceil(math.Log2(float64(mmr.cfg[k].Size))) - 1)
		mmr.cfg[k].Seq = make([]int, mmr.cfg[k].Size)
		for i := 0; i < mmr.cfg[k].Size; i++ {
			mmr.cfg[k].Seq[i] = i
		}
		for j, _ := range mmr.cfg[k].Regs {
			e = mmr.cfg[k].Regs[j].parse(mmr, mmr.cfg[k].Dw)
			if e != nil {
				return e
			}
		}
		mmr.converted[k], e = mmr.cfg[k].convert()
		if e != nil {
			return e
		}
	}
	return nil
}

func (mmr *mmr_gen) dump_all() (e error) {
	for k, _ := range mmr.cfg {
		e = mmr.dump(k)
		if e != nil {
			return e
		}
	}
	return nil
}

func (reg *Register) parse(ck checker, bus_dw int) error {
	e := reg.parse_event(bus_dw)
	if e != nil {
		return e
	}
	if reg.IsEvent() {
		return nil
	}
	return reg.parse_chunks(ck)
}

func (reg *Register) parse_event(bus_dw int) error {
	reg.Event = strings.TrimSpace(reg.Event)
	if reg.Event == "" {
		reg.Event = event_none
	}
	switch reg.Event {
	case event_none:
		return nil
	case event_write, event_any, event_one, event_zero:
	default:
		return fmt.Errorf("MMR register %s has invalid event %q", reg.Name, reg.Event)
	}
	byte_addr, bit, has_bit, e := reg.parse_event_location()
	if e != nil {
		return e
	}
	if (reg.Event == event_one || reg.Event == event_zero) && !has_bit {
		return fmt.Errorf("MMR register %s event %s requires a bit-qualified location", reg.Name, reg.Event)
	}
	reg.EventCond = make_event_condition(reg.Event, bus_dw, byte_addr, bit)
	return nil
}

func (reg Register) IsEvent() bool {
	return reg.Event != "" && reg.Event != event_none
}

func (reg *Register) parse_event_location() (byte_addr, bit int, has_bit bool, e error) {
	ss := strings.Split(reg.At, ",")
	addr := strings.TrimSpace(ss[0])
	loc, e := parse_location(addr)
	if e != nil {
		return 0, 0, false, fmt.Errorf("Error: jtframe mmr cannot parse event location %s for register %s: %w", addr, reg.Name, e)
	}
	if !loc.has_bit {
		return loc.byte_addr, 0, false, nil
	}
	if loc.has_range {
		return 0, 0, false, fmt.Errorf("MMR register %s event location must select one bit", reg.Name)
	}
	if loc.msb < 0 || loc.msb > 7 {
		return 0, 0, false, fmt.Errorf("MMR register %s event bit must be between 0 and 7", reg.Name)
	}
	return loc.byte_addr, loc.msb, true, nil
}

var location_re = regexp.MustCompile(`^(0[xX][0-9A-Fa-f]+|0[0-7]+|\d+)(?:\[(0[xX][0-9A-Fa-f]+|0[0-7]+|\d+)(?::(0[xX][0-9A-Fa-f]+|0[0-7]+|\d+))?\])?$`)

type location struct {
	byte_addr, msb, lsb int
	has_bit, has_range  bool
}

// parse_location reads byte, byte[bit] or byte[msb:lsb]. A plain byte
// selects bits 7 to 0
func parse_location(text string) (loc location, e error) {
	matches := location_re.FindStringSubmatch(text)
	if matches == nil {
		return loc, fmt.Errorf("wrong format, expecting byte, byte[bit] or byte[msb:lsb]")
	}
	var values [3]int
	for k, each := range matches[1:] {
		if each == "" {
			continue
		}
		a, e := strconv.ParseInt(each, 0, 16)
		if e != nil {
			return loc, e
		}
		values[k] = int(a)
	}
	loc.byte_addr, loc.msb, loc.lsb = values[0], 7, 0
	loc.has_bit, loc.has_range = matches[2] != "", matches[3] != ""
	if loc.has_bit {
		loc.msb, loc.lsb = values[1], values[1]
	}
	if loc.has_range {
		loc.lsb = values[2]
	}
	return loc, nil
}

func make_event_condition(event string, bus_dw, byte_addr, bit int) string {
	var write_cond, access_cond string
	din_bit := bit
	if bus_dw == 16 {
		lane := byte_addr & 1
		word_addr := byte_addr >> 1
		write_cond = fmt.Sprintf("cs && !rnw && addr=='d%d && !dsn[%d]", word_addr, lane)
		access_cond = fmt.Sprintf("cs && addr=='d%d && (rnw || !dsn[%d])", word_addr, lane)
		din_bit = bit + lane*8
	} else {
		write_cond = fmt.Sprintf("cs && !rnw && addr=='d%d", byte_addr)
		access_cond = fmt.Sprintf("cs && addr=='d%d", byte_addr)
	}
	switch event {
	case event_write:
		return write_cond
	case event_any:
		return access_cond
	case event_one:
		return fmt.Sprintf("%s && din[%d]==1'b1", write_cond, din_bit)
	case event_zero:
		return fmt.Sprintf("%s && din[%d]==1'b0", write_cond, din_bit)
	default:
		return ""
	}
}

func (reg *Register) parse_chunks(ck checker) error {
	ss := strings.Split(reg.At, ",")
	for j, _ := range ss {
		ss[j] = strings.TrimSpace(ss[j])
	}
	reg.Chunks = make([]Chunk, len(ss))
	for m := range ss {
		loc, e := parse_location(ss[m])
		if e != nil {
			return fmt.Errorf("Error: jtframe mmr cannot parse location %s\n", ss[m])
		}
		aux := &reg.Chunks[m]
		aux.Byte, aux.Msb, aux.Lsb = loc.byte_addr, loc.msb, loc.lsb
		if e := ck.check(aux.Byte, aux.Lsb, aux.Msb); e != nil {
			return e
		}
	}
	return nil
}

func (mmr *mmr_gen) check(bytenum, lsb, msb int) error {
	if bytenum < 0 || bytenum >= 1024 {
		return fmt.Errorf("jtframe mmr: Cannot allocate more than 1kB")
	}
	if msb < lsb {
		return fmt.Errorf("jtframe mmr: Wrong MSB-LSB order, got %d->%d", lsb, msb)
	}
	if msb > 7 {
		return fmt.Errorf("jtframe mmr: MSB must be less than 8")
	}
	for i := lsb; i <= msb; i++ {
		pos := bytenum<<3 + i
		if mmr.bits[pos] == 1 {
			return fmt.Errorf("MMR bit %d of byte %d is already in use", i, bytenum)
		}
		mmr.bits[pos] = 1
	}
	return nil
}

func (cfg MMRdef) convert() (conv string, e error) {
	tpath := common.FrameworkPath("hdl", "inc", "mmr.v")
	t, e := template.New("mmr.v").Funcs(sprig.FuncMap()).ParseFiles(tpath)
	if e != nil {
		return "", e
	}
	var buffer bytes.Buffer
	e = t.Execute(&buffer, cfg)
	if e != nil {
		return "", e
	}
	return buffer.String(), nil
}

func (mmr *mmr_gen) dump(k int) error {
	// Dump the file
	fname := fmt.Sprintf("%s.v", mmr.cfg[k].Module)
	outpath := filepath.Join(mmr.hdl_path, fname)
	return os.WriteFile(outpath, []byte(mmr.converted[k]), 0644)
}

func sanity_check(cfg []MMRdef) error {
	for _, each := range cfg {
		if each.Name == "" {
			return fmt.Errorf("Error: MMR without name")
		}
		if each.Size < 4 {
			return fmt.Errorf("Error: %s's MMR size is less than 4", each.Name)
		}
		if len(each.Regs) == 0 {
			return fmt.Errorf("Error: %s's MMR does not have any output", each.Name)
		}
		for _, reg := range each.Regs {
			if reg.Name == "" {
				return fmt.Errorf("Error: %s's MMR has unnamed registers", each.Name)
			}
			if reg.Dw == 0 && (reg.Event == "" || reg.Event == event_none) {
				return fmt.Errorf("Error: %s's MMR has register %s with no size", each.Name, reg.Name)
			}
			if reg.At == "" {
				return fmt.Errorf("Error: %s's MMR has register %s with no location", each.Name, reg.Name)
			}
		}
	}
	return nil
}
