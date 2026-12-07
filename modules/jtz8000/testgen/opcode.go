package main

// Opcode patterns from the MAME handler names (handlers.tsv), so that every
// test and timing case can be checked to contain the form it declares.

import (
	_ "embed"
	"fmt"
	"strconv"
	"strings"
)

//go:embed handlers.tsv
var handlers_tsv string

// nibble is one 4-bit field of the first instruction word
type nibble struct {
	mask, val int
	nonzero   bool
}

// OpPattern matches the first word of a form
type OpPattern struct {
	nib     [4]nibble
	handler string
}

func load_patterns() (map[FormKey]OpPattern, error) {
	pats := make(map[FormKey]OpPattern)
	for _, l := range strings.Split(handlers_tsv, "\n") {
		if l=="" || l[0]=='#' { continue }
		f := strings.Split(l, "\t")
		if len(f)!=3 { return nil, fmt.Errorf("handlers.tsv: bad line %q", l) }
		p, e := parse_handler(f[2]); if e!=nil { return nil, e }
		pats[FormKey{f[0], f[1]}] = p
	}
	return pats, nil
}

// parse_handler reads names such as Z41_ssN0_dddd_addr or ZB3_dddd_0001_imm8
func parse_handler(h string) (OpPattern, error) {
	p := OpPattern{handler: h}
	if !strings.HasPrefix(h, "Z") { return p, fmt.Errorf("bad handler %s", h) }
	parts := strings.Split(h[1:], "_")
	var nibs []nibble
	for _, c := range parts[0] {
		v, e := strconv.ParseInt(string(c), 16, 8); if e!=nil { return p, fmt.Errorf("bad handler %s", h) }
		nibs = append(nibs, nibble{mask: 15, val: int(v)})
	}
	for _, f := range parts[1:] {
		switch f {
		case "dddd", "ssss", "cccc", "xxxx", "aaaa", "bbbb", "imm4", "imm4m1", "nmin1":
			nibs = append(nibs, nibble{})
		case "ddN0", "ssN0":
			nibs = append(nibs, nibble{nonzero: true})
		case "dsp8", "imm8":
			if len(nibs)%4==0 { nibs = append(nibs, nibble{}, nibble{}, nibble{}, nibble{}) } else { nibs = append(nibs, nibble{}, nibble{}) }
		case "1dsp7":
			nibs = append(nibs, nibble{mask: 8, val: 8}, nibble{})
		case "dsp12":
			nibs = append(nibs, nibble{}, nibble{}, nibble{})
		case "addr", "imm16", "dsp16":
			nibs = append(nibs, nibble{}, nibble{}, nibble{}, nibble{})
		case "imm32":
			for k := 0; k<8; k++ { nibs = append(nibs, nibble{}) }
		default:
			if len(f)!=4 { return p, fmt.Errorf("handler %s: unknown field %s", h, f) }
			var n nibble
			for k, c := range f {
				bit := 8 >> k
				switch c {
				case '0': n.mask |= bit
				case '1': n.mask |= bit; n.val |= bit
				}
			}
			nibs = append(nibs, n)
		}
	}
	if len(nibs)<4 { return p, fmt.Errorf("handler %s is shorter than a word", h) }
	copy(p.nib[:], nibs[:4])
	return p, nil
}

func (p OpPattern) match(w int) bool {
	for k, n := range p.nib {
		v := (w >> (12 - 4*k)) & 15
		if v&n.mask!=n.val { return false }
		if n.nonzero && v==0 { return false }
	}
	return true
}

// contains_form tells whether one of the instruction first words matches
func (p OpPattern) contains_form(words []int) bool {
	for _, w := range words {
		if p.match(w) { return true }
	}
	return false
}
