/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"bytes"
	"fmt"
	"math/bits"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"text/template"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
	. "jotego/jtframe/xmlnode"

	"github.com/Masterminds/sprig/v3" // more template functions
)

const header_addr_width = 8

func (hdr *HeaderCfg) MakeVerilog(corename string) ([]byte, error) {
	if len(hdr.Registers) == 0 {
		return nil, nil
	}
	info := struct {
		Core      string
		AddrMSB   int
		Names     []reg_names
		Registers []reg_info
	}{
		Core:      corename,
		AddrMSB:   bits.Len(uint(hdr.len-1)) - 1,
		Names:     hdr.make_reg_names(),
		Registers: hdr.make_reg_info(),
	}
	tpath := common.FrameworkPath("hdl", "inc", "header.v")
	t := template.New("header.v").Funcs(sprig.FuncMap())
	_, e := t.ParseFiles(tpath)
	wrap := func() error { return fmt.Errorf("%w while parsing file header.v", e) }
	if e != nil {
		return nil, wrap()
	}
	var buffer bytes.Buffer
	if e = t.Execute(&buffer, info); e != nil {
		return nil, wrap()
	}
	return buffer.Bytes(), nil
}

type reg_names struct {
	Name string
	Msb  int
}

type reg_info struct {
	Name, Index      string
	Msb, Lsb, Offset int
}

func (hdr HeaderCfg) make_reg_names() (names []reg_names) {
	names = make([]reg_names, len(hdr.Registers))
	for k, reg := range hdr.Registers {
		reg.calc_pos()
		names[k].Name = reg.Name
		names[k].Msb = reg.bitwidth - 1
	}
	return names
}

func (hdr HeaderCfg) make_reg_info() (info []reg_info) {
	info = make([]reg_info, 0, len(hdr.Registers))
	for _, reg := range hdr.Registers {
		reg.calc_pos()
		for _, part := range reg.parts {
			var r reg_info
			r.Name = reg.Name
			r.Offset = part.offset
			if part.msb == part.lsb {
				r.Index = fmt.Sprintf("[%d]", part.lsb)
			} else {
				r.Index = fmt.Sprintf("[%d:%d]", part.msb, part.lsb)
			}
			if len(reg.parts) > 1 {
				part_dw := part.msb - part.lsb + 1
				if part_dw == 1 {
					r.Name = fmt.Sprintf("%s[%d]", r.Name, part.at)
				} else {
					r.Name = fmt.Sprintf("%s[%d:%d]", r.Name, part.at+part_dw-1, part.at)
				}
			}
			info = append(info, r)
		}
	}
	return info
}

// header_part is the header of one machine: the XML node that holds the
// inline bytes and the bytes taken by embedded regions
type header_part struct {
	node     *XMLNode
	embedded int
}

func (hdr *HeaderCfg) MakeNode(parent *XMLNode) (part header_part) {
	if hdr.len > 0 {
		hdr.make_info_comment(parent)
		part.node = parent.AddNode("part")
		part.node.SetIndent()
	}
	return part
}

func (hdr *HeaderCfg) add_block(parent *XMLNode, volume int) {
	if hdr.len == 0 {
		return
	}
	block := make([]byte, macros.HEADER_BLOCK)
	block[0] = byte(volume)
	parent.AddComment("JTFRAME header block: volume and reserved bytes")
	parent.AddNode("part").SetText(strings.TrimSpace(hexdump(block, 8)))
}

func (hdr *HeaderCfg) payload(rom *XMLNode) (nodes []*XMLNode) {
	for _, node := range rom.GetChildren() {
		if !node.IsComment() {
			nodes = append(nodes, node)
		}
	}
	if hdr.len == 0 {
		return nodes
	}
	inline := 2
	for inline > 0 && len(nodes) > 0 {
		if nodes[0].GetAttr("name") == "" && len(nodes[0].GetChildren()) == 0 {
			inline--
		}
		nodes = nodes[1:]
	}
	return nodes
}

func (hdr *HeaderCfg) core_len() int {
	return max(0, hdr.len-macros.HEADER_BLOCK)
}

func (cfg *HeaderCfg) make_info_comment(parent *XMLNode) {
	var info strings.Builder
	if len(cfg.Info) > 0 {
		info.WriteString(cfg.Info)
	}
	for _, reg := range cfg.Registers {
		if reg.Desc == "" {
			continue
		}
		info.WriteString(fmt.Sprintf("\n%6s: %-10s %s", reg.Pos, reg.Name, reg.Desc))
	}
	parent.AddComment(info.String())
}

func (hdr *HeaderCfg) FillData(part header_part, reg_offsets map[string]int, total int, machine *MachineXML) (e error) {
	if part.node == nil {
		return nil
	}
	if part.embedded > hdr.core_len() {
		return fmt.Errorf("Embedded regions need %d bytes but only %d are available with JTFRAME_HEADER=%d", part.embedded, hdr.core_len(), hdr.len)
	}
	headbytes := make_byte_slice(byte(hdr.Fill), hdr.core_len()-part.embedded) // inline bytes
	if e = hdr.bank_offset(headbytes, reg_offsets, total); e != nil {
		return e
	}
	if e = hdr.check_data_offset_overlap(machine); e != nil {
		return e
	}
	if headbytes, e = hdr.parse_data(headbytes, machine); e != nil {
		return e
	}
	headbytes, e = hdr.parse_regs(headbytes, machine)
	if e != nil {
		return e
	}
	part.node.SetText(hexdump(headbytes, 8))
	return nil
}

func make_byte_slice(fill byte, length int) []byte {
	buffer := make([]byte, length)
	for k, _ := range buffer {
		buffer[k] = fill
	}
	return buffer
}

func (cfg HeaderCfg) bank_offset(headbytes []byte, reg_offsets map[string]int, total int) error {
	if len(cfg.Offset.Regions) == 0 {
		return nil
	}
	if cfg.Offset.Start < 0 || max(10, cfg.Offset.Start+len(cfg.Offset.Regions)*2) > len(headbytes) {
		return fmt.Errorf("header.offset table does not fit in the %d inline header bytes", len(headbytes))
	}
	for fill := len(cfg.Offset.Regions); fill < 5; fill++ {
		// fill in with FFFF to cover 4 banks + PROM start
		cfg.set_offset(headbytes, fill<<1, false, 0, 0xffff)
	}
	unknown_regions := make([]string, 0)
	pos := cfg.Offset.Start
	for _, r := range cfg.Offset.Regions {
		offset, ok := reg_offsets[r]
		optional := slices.Contains(cfg.Offset.Optional, r)
		if optional && !ok {
			if total > cfg.Offset.AbsentThreshold() {
				return fmt.Errorf("ROM payload 0x%X reaches the absent region %s at 0x%X", total, r, cfg.Offset.AbsentThreshold())
			}
			cfg.set_offset(headbytes, pos, false, 0, 0xffff)
			pos += 2
			continue
		}
		if !ok {
			unknown_regions = append(unknown_regions, r)
			offset = 0
		}
		if offset>>cfg.Offset.Bits > 0xffff {
			return fmt.Errorf("region %s starts at 0x%X, which does not fit in the 16-bit header table with offset.bits=%d",
				r, offset, cfg.Offset.Bits)
		}
		if optional && (offset >= cfg.Offset.AbsentThreshold() || ((offset>>cfg.Offset.Bits)<<cfg.Offset.Bits) != offset) {
			return fmt.Errorf("optional ROM region %s start 0x%X cannot be represented with offset.bits=%d", r, offset, cfg.Offset.Bits)
		}
		cfg.set_offset(headbytes, pos, cfg.Offset.Reverse, cfg.Offset.Bits, offset)
		pos += 2
	}
	if len(unknown_regions) > 0 {
		fmt.Printf("\tmissing region(s)")
		for _, uk := range unknown_regions {
			fmt.Printf(" %s", uk)
		}
		fmt.Printf(". Offset set to zero in the header\n")
	}
	return nil
}

// AbsentThreshold is the byte address the downloader decodes from FFFF.
func (o HeaderOffset) AbsentThreshold() int {
	return (0xffff << o.Bits) & ((1 << 27) - 1)
}

func (cfg HeaderCfg) set_offset(headbytes []byte, pos int, reverse bool, bits, offset int) {
	offset >>= bits
	headbytes[pos] = byte((offset >> 8) & 0xff)
	headbytes[pos+1] = byte(offset & 0xff)
	if reverse {
		aux := headbytes[pos]
		headbytes[pos] = headbytes[pos+1]
		headbytes[pos+1] = aux
	}
}

func (hdr HeaderCfg) parse_data(headbytes []byte, machine *MachineXML) ([]byte, error) {
	for _, each := range hdr.Data {
		if each.Match(machine) == 0 {
			continue
		}
		if each.Dev != "" && !has_dev(each.Dev, machine.Devices) {
			continue
		}
		rawbytes := hdr.get_entry_bytes(each, machine)
		pos := each.Offset
		if pos < 0 || pos+len(rawbytes) > len(headbytes) {
			return nil, fmt.Errorf("header data at offset %d (%d bytes) does not fit in the %d inline header bytes",
				pos, len(rawbytes), len(headbytes))
		}
		copy(headbytes[pos:], rawbytes)
	}
	return headbytes, nil
}

func has_dev(name string, devs []MameDevice) bool {
	found := false
	for _, ref := range devs {
		if name == ref.Name {
			found = true
			break
		}
	}
	return found
}

func (cfg HeaderCfg) get_entry_bytes(data_entry HeaderData, machine *MachineXML) []byte {
	if data_entry.Pcb_id {
		id := bestMatch(len(cfg.PCBs), func(k int) int { return cfg.PCBs[k].Match(machine) })
		return []byte{byte(id)}
	} else {
		return rawdata2bytes(data_entry.Data)
	}
}

func (hdr *HeaderCfg) parse_regs(headbytes []byte, machine *MachineXML) ([]byte, error) {
	filled := make([]byte, len(headbytes))
	copy(filled, headbytes)
	for k, _ := range hdr.Registers {
		e := hdr.Registers[k].apply(filled, machine)
		if e != nil {
			return nil, e
		}
	}
	return filled, nil
}

func (reg *HeaderReg) apply(headbytes []byte, machine *MachineXML) error {
	if len(reg.Values) == 0 {
		return nil
	}
	last_match := 0
	fill := 0
	for _, value := range reg.Values {
		match := value.Match(machine)
		if value.Dev != "" && !has_dev(value.Dev, machine.Devices) {
			continue
		}
		if match != 0 && match >= last_match {
			last_match = match
			fill = value.Value
		}
	}
	var e error
	e = reg.calc_pos()
	if e != nil {
		return e
	}
	e = reg.apply_value_to_header(headbytes, fill)
	return e
}

// Read returns the register value stored in the header bytes
func (reg *HeaderReg) Read(headbytes []byte) (int, error) {
	if e := reg.calc_pos(); e != nil {
		return 0, e
	}
	value := 0
	for _, part := range reg.parts {
		if part.offset >= len(headbytes) {
			return 0, fmt.Errorf("header register offset %d outside ROM length %d", part.offset, len(headbytes))
		}
		mask := 1<<(part.msb-part.lsb+1) - 1
		value |= ((int(headbytes[part.offset]) >> part.lsb) & mask) << part.at
	}
	return value, nil
}

func (reg *HeaderReg) calc_pos() (e error) {
	pos_expr := strings.Split(reg.Pos, ",")
	if len(pos_expr) == 0 {
		return fmt.Errorf("Header register has no position in TOML file")
	}
	reg.parts = make([]headerRegPart, len(pos_expr))
	reg.bitwidth = 0
	for k, pos := range slices.Backward(pos_expr) {

		e = reg.parse_pos(k, pos)
		if e != nil {
			return e
		}
		reg.update_bitwidth(k)
	}
	return nil
}

var header_pos_re = regexp.MustCompile("^([0-9]+)\\[([0-7]):?([0-7])?\\]$")

func (reg *HeaderReg) parse_pos(k int, pos string) error {
	var aux int64
	var e error
	chunks := header_pos_re.FindStringSubmatch(pos)
	if total := len(chunks); total != 4 {
		return fmt.Errorf("Wrong position specification for header register %s. Expecting byte[MSB:LSB] or byte[bit], found %s (%d chunks)",
			reg.Name, pos, total)
	}
	part := &reg.parts[k]
	aux, e = strconv.ParseInt(chunks[1], 10, 32)
	if e != nil {
		return fmt.Errorf("header register %s: %w", reg.Name, e)
	}
	part.offset = int(aux)
	aux, _ = strconv.ParseInt(chunks[2], 10, 32) // one digit 0-7
	part.msb = int(aux)
	part.lsb = part.msb
	if chunks[3] != "" {
		aux, _ = strconv.ParseInt(chunks[3], 10, 32)
		part.lsb = int(aux)
	}
	e = reg.validate_pos(part)
	if e != nil {
		return e
	}
	if part.msb == part.lsb {
		part.mask = 1 << part.msb
	} else {
		part.mask = (1 << (part.msb + 1)) - 1
		part.mask = part.mask & ^((1 << part.lsb) - 1)
	}
	return nil
}

func (reg *HeaderReg) validate_pos(part *headerRegPart) error {
	if part.lsb > part.msb {
		return fmt.Errorf("Wrong position specification for header register %s. Expecting byte[MSB:LSB] but found LSB>MSB in %s",
			reg.Name, reg.Pos)
	}
	if part.msb > 7 || part.lsb < 0 {
		return fmt.Errorf("MSB cannot be more than 7 and LSB cannot be less than 0, but found %d:%d in header register %s", part.msb, part.lsb, reg.Name)
	}
	return nil
}

func (reg *HeaderReg) update_bitwidth(k int) {
	reg.parts[k].at = reg.bitwidth
	reg.bitwidth += reg.parts[k].msb - reg.parts[k].lsb + 1
}

func (reg *HeaderReg) apply_value_to_header(headbytes []byte, value int) error {
	for _, chunk := range reg.parts {
		if chunk.offset >= len(headbytes) {
			return fmt.Errorf("Header register offset %d too big for header length %d", chunk.offset, len(headbytes))
		}
		value_mask := 1<<(chunk.msb-chunk.lsb+1) - 1
		valid_bits := byte(value>>chunk.at) & byte(value_mask)
		headbytes[chunk.offset] = (headbytes[chunk.offset] & byte(^chunk.mask)) | (valid_bits << chunk.lsb)
	}
	return nil
}
func (hdr HeaderCfg) check_data_offset_overlap(machine *MachineXML) error {
	if len(hdr.Offset.Regions) == 0 {
		return nil
	}
	start := hdr.Offset.Start
	end := start + (len(hdr.Offset.Regions) << 1)
	for _, each := range hdr.Data {
		if each.Match(machine) == 0 {
			continue
		}
		if each.Dev != "" && !has_dev(each.Dev, machine.Devices) {
			continue
		}
		rawbytes := hdr.get_entry_bytes(each, machine)
		data_start := each.Offset
		data_end := data_start + len(rawbytes)
		if data_start < end && start < data_end {
			return fmt.Errorf("header data at %X-%X overwrites header.offset table at %X-%X", data_start, data_end-1, start, end-1)
		}
	}
	return nil
}

func (hdr *HeaderCfg) validate_registers() error {
	if len(hdr.Registers) == 0 {
		return nil
	}
	if hdr.len > 1<<header_addr_width {
		return fmt.Errorf("header.registers supports up to %d bytes but JTFRAME_HEADER=%d", 1<<header_addr_width, hdr.len)
	}
	taken := hdr.data_bytes()
	owner := make(map[int]string)
	for k := range hdr.Registers {
		reg := &hdr.Registers[k]
		if e := reg.calc_pos(); e != nil {
			return e
		}
		for _, part := range reg.parts {
			if part.offset >= hdr.core_len() {
				return fmt.Errorf("header register %s at byte %d does not fit in the %d bytes available with JTFRAME_HEADER=%d", reg.Name, part.offset, hdr.core_len(), hdr.len)
			}
			if user := taken[part.offset]; user != "" && len(reg.Values) > 0 {
				return fmt.Errorf("header register %s sets byte %d, already used by header.%s", reg.Name, part.offset, user)
			}
			for bit := part.lsb; bit <= part.msb; bit++ {
				pos := part.offset<<3 + bit
				if owner[pos] != "" {
					return fmt.Errorf("header registers %s and %s overlap at %d[%d]", owner[pos], reg.Name, part.offset, bit)
				}
				owner[pos] = reg.Name
			}
		}
	}
	return nil
}

func (hdr *HeaderCfg) data_bytes() map[int]string {
	taken := make(map[int]string)
	if regions := len(hdr.Offset.Regions); regions > 0 {
		for k := range regions * 2 {
			taken[hdr.Offset.Start+k] = "offset"
		}
		for k := regions * 2; k < 10; k++ {
			taken[k] = "offset"
		}
	}
	for _, each := range hdr.Data {
		length := 1
		if !each.Pcb_id {
			length = len(rawdata2bytes(each.Data))
		}
		for k := range length {
			taken[each.Offset+k] = "data"
		}
	}
	return taken
}
