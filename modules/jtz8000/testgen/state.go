package main

// Expected CPU state and the check strings that update it

import (
	"fmt"
	"regexp"
	"strconv"
	"strings"
)

// Zilog FCW bits
const (
	FCW_C    = 1 << 7
	FCW_Z    = 1 << 6
	FCW_S    = 1 << 5
	FCW_PV   = 1 << 4
	FCW_D    = 1 << 3
	FCW_H    = 1 << 2
	FCW_NVIE = 1 << 11
	FCW_VIE  = 1 << 12
	FCW_SN   = 1 << 14
	FCW_SEG  = 1 << 15
	// bits that exist on the Z8002. SEG reads as zero, EPA (13) and 10-8, 1-0 are not checked
	FCW_DEFINED = FCW_SEG | FCW_SN | FCW_VIE | FCW_NVIE | 0xFC
)

// State is the expected value of the observable registers. A zero mask bit means "don't care"
type State struct {
	R        [16]uint16
	RMask    [16]uint16
	FCW      uint16
	FCWMask  uint16
	PSAP     uint16
	PSAPMask uint16
}

// MemCheck is a one-shot memory comparison
type MemCheck struct {
	Addr  int
	Size  int // 1, 2 or 4 bytes
	Value uint32
}

var (
	reg_re = regexp.MustCompile(`^(r|rh|rl|rr)(\d+)$`)
	mem_re = regexp.MustCompile(`^([bwl]?)\[(.+)\]$`)
)

// reset_state is the state after reset with the default PSA (FCW=reset_fcw)
func reset_state(fcw int) State {
	return State{FCW: uint16(fcw), FCWMask: FCW_DEFINED}
}

// parse_number accepts 1234h, 0CEh, 0x1234, $1234, %1010, decimal and negative decimal
func parse_number(s string) (int64, error) {
	s = strings.TrimSpace(s)
	neg := false
	if strings.HasPrefix(s, "-") { neg = true; s = s[1:] }
	var v uint64
	var e error
	ls := strings.ToLower(s)
	switch {
	case strings.HasPrefix(ls, "0x"): v, e = strconv.ParseUint(ls[2:], 16, 64)
	case strings.HasPrefix(ls, "$"): v, e = strconv.ParseUint(ls[1:], 16, 64)
	case strings.HasPrefix(ls, "%"): v, e = strconv.ParseUint(ls[1:], 2, 64)
	case strings.HasSuffix(ls, "h"): v, e = strconv.ParseUint(ls[:len(ls)-1], 16, 64)
	default: v, e = strconv.ParseUint(ls, 10, 64)
	}
	if e!=nil { return 0, fmt.Errorf("bad number %q", s) }
	if neg { return -int64(v), nil }
	return int64(v), nil
}

// apply parses a check string such as "r3=1234h, c=1, z=0, [2000h]=55AAh" and
// updates the state. It returns the one-shot memory checks.
// Values that are not numbers are looked up with resolve (assembler labels).
func (st *State) apply(check string, resolve func(string) (int, error)) ([]MemCheck, error) {
	var mem []MemCheck
	for _, pair := range strings.Split(check, ",") {
		pair = strings.TrimSpace(pair)
		if pair=="" { continue }
		kv := strings.SplitN(pair, "=", 2)
		if len(kv)!=2 { return nil, fmt.Errorf("missing '=' in %q", pair) }
		name := strings.ToLower(strings.TrimSpace(kv[0]))
		sval := strings.TrimSpace(kv[1])
		dontcare := strings.ToLower(sval)=="x"
		var v int64
		if !dontcare {
			var e error
			v, e = parse_number(sval)
			if e!=nil && resolve!=nil {
				if a, e2 := resolve(sval); e2==nil { v, e = int64(a), nil }
			}
			if e!=nil { return nil, fmt.Errorf("%q: %w", pair, e) }
		}
		if m := mem_re.FindStringSubmatch(name); m!=nil {
			if dontcare { return nil, fmt.Errorf("memory checks cannot be x: %q", pair) }
			mc, e := make_memcheck(m[1], m[2], v); if e!=nil { return nil, fmt.Errorf("%q: %w", pair, e) }
			mem = append(mem, mc)
			continue
		}
		e := st.set(name, v, dontcare); if e!=nil { return nil, fmt.Errorf("%q: %w", pair, e) }
	}
	return mem, nil
}

func make_memcheck(size, saddr string, v int64) (MemCheck, error) {
	a, e := parse_number(saddr); if e!=nil { return MemCheck{}, e }
	mc := MemCheck{Addr: int(a) & 0xffff, Size: 2}
	switch size {
	case "b": mc.Size = 1
	case "l": mc.Size = 4
	}
	if mc.Size>1 && mc.Addr&1!=0 { return mc, fmt.Errorf("word/long memory check at odd address") }
	if !fits(v, mc.Size*8) { return mc, fmt.Errorf("value does not fit in %d bits", mc.Size*8) }
	mc.Value = uint32(v) & uint32((uint64(1)<<(8*mc.Size))-1)
	return mc, nil
}

// fits accepts unsigned or two's complement values of the given width
func fits(v int64, bits int) bool {
	return v < (int64(1)<<bits) && v >= -(int64(1)<<(bits-1))
}

func (st *State) set(name string, v int64, dc bool) error {
	switch name {
	case "c": return st.set_flag(FCW_C, v, dc)
	case "z": return st.set_flag(FCW_Z, v, dc)
	case "s": return st.set_flag(FCW_S, v, dc)
	case "v", "p", "pv": return st.set_flag(FCW_PV, v, dc)
	case "d": return st.set_flag(FCW_D, v, dc)
	case "h": return st.set_flag(FCW_H, v, dc)
	case "fcw":
		if dc { st.FCWMask = 0; return nil }
		if !fits(v, 16) { return fmt.Errorf("value too large") }
		st.FCW, st.FCWMask = uint16(v)&FCW_DEFINED, FCW_DEFINED
		return nil
	case "psap":
		if dc { st.PSAPMask = 0; return nil }
		if !fits(v, 16) { return fmt.Errorf("value too large") }
		st.PSAP, st.PSAPMask = uint16(v), 0xffff
		return nil
	}
	m := reg_re.FindStringSubmatch(name)
	if m==nil { return fmt.Errorf("unknown name %s", name) }
	n, _ := strconv.Atoi(m[2])
	switch m[1] {
	case "r":
		if n>15 { return fmt.Errorf("no register %s", name) }
		return st.set_reg(n, 0xffff, v, 16, dc)
	case "rh", "rl":
		if n>7 { return fmt.Errorf("no register %s", name) }
		if m[1]=="rh" { return st.set_reg(n, 0xff00, v<<8, 8, dc) }
		return st.set_reg(n, 0x00ff, v, 8, dc)
	case "rr":
		if n>14 || n&1!=0 { return fmt.Errorf("no register %s", name) }
		if !dc && !fits(v, 32) { return fmt.Errorf("value too large") }
		e := st.set_reg(n, 0xffff, (v>>16)&0xffff, 16, dc); if e!=nil { return e }
		return st.set_reg(n+1, 0xffff, v&0xffff, 16, dc)
	}
	return fmt.Errorf("unknown name %s", name)
}

func (st *State) set_flag(bit uint16, v int64, dc bool) error {
	if dc { st.FCWMask &^= bit; return nil }
	if v!=0 && v!=1 { return fmt.Errorf("flags take 0, 1 or x") }
	st.FCWMask |= bit
	if v==1 { st.FCW |= bit } else { st.FCW &^= bit }
	return nil
}

func (st *State) set_reg(n int, mask uint16, v int64, bits int, dc bool) error {
	if dc { st.RMask[n] &^= mask; return nil }
	if bits==8 {
		raw := v
		if mask==0xff00 { raw = v >> 8 }
		if !fits(raw, 8) { return fmt.Errorf("value too large for a byte register") }
	} else if !fits(v, 16) {
		return fmt.Errorf("value too large for a word register")
	}
	st.RMask[n] |= mask
	st.R[n] = (st.R[n] &^ mask) | (uint16(v) & mask)
	return nil
}
