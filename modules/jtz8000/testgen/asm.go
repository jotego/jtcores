package main

// Assembly of Z8002 programs with ASL (asl + p2hex)

import (
	"bufio"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
)

// Assembly is the result of assembling one source file
type Assembly struct {
	src   []string    // source lines, without the header
	head  int         // number of header lines before src
	lines []AsmInfo   // one entry per src line
	image *Image      // bytes emitted by the assembler
	syms  map[string]int
}

// AsmInfo describes what one source line produced
type AsmInfo struct {
	Addr  int
	Bytes int
	Words []int
}

// Image is a 64 kB big-endian memory image
type Image struct {
	b   [65536]byte
	set [65536]bool
}

var asm_header = []string{
	"\tcpu z8002",
	"\tsupmode on",
	"\tpage 0,0",
}

var (
	lst_line_re = regexp.MustCompile(`^\s*(\d+)/\s*([0-9A-Fa-f]+) : (.*)$`)
	lst_cont_re = regexp.MustCompile(`^\s+([0-9A-Fa-f]+) : (.*)$`)
	label_re    = regexp.MustCompile(`^\s*([A-Za-z_][A-Za-z0-9_]*):`)
)

// assemble writes src to a temporary folder, runs ASL and parses the results
func assemble(src []string) (*Assembly, error) {
	dir, e := os.MkdirTemp("", "jtz8000asm"); if e!=nil { return nil, e }
	defer os.RemoveAll(dir)
	as := &Assembly{src: src, head: len(asm_header), syms: make(map[string]int)}
	e = as.write(dir); if e!=nil { return nil, e }
	e = as.run_asl(dir); if e!=nil { return nil, e }
	e = as.parse_listing(filepath.Join(dir, "prog.lst")); if e!=nil { return nil, e }
	as.image = &Image{}
	e = as.image.load_ihex(filepath.Join(dir, "prog.hex")); if e!=nil { return nil, e }
	return as, nil
}

func (as *Assembly) write(dir string) error {
	var sb strings.Builder
	for _, l := range asm_header { sb.WriteString(l + "\n") }
	for _, l := range as.src {
		if strings.ContainsAny(l, "\n\r") { return fmt.Errorf("assembly line contains a new line: %q", l) }
		sb.WriteString(l + "\n")
	}
	return os.WriteFile(filepath.Join(dir, "prog.asm"), []byte(sb.String()), 0644)
}

func (as *Assembly) run_asl(dir string) error {
	cmd := exec.Command("asl", "-q", "-L", "prog.asm")
	cmd.Dir = dir
	out, e := cmd.CombinedOutput()
	if e!=nil {
		return fmt.Errorf("asl failed:\n%s%s", string(out), as.error_lines(string(out)))
	}
	cmd = exec.Command("p2hex", "-q", "-F", "Intel", "prog.p", "prog.hex")
	cmd.Dir = dir
	out, e = cmd.CombinedOutput()
	if e!=nil { return fmt.Errorf("p2hex failed:\n%s", string(out)) }
	return nil
}

var asl_err_re = regexp.MustCompile(`prog\.asm\((\d+)\)`)

// error_lines shows the source lines that ASL complains about
func (as *Assembly) error_lines(log string) string {
	var sb strings.Builder
	for _, m := range asl_err_re.FindAllStringSubmatch(log, 20) {
		n, _ := strconv.Atoi(m[1])
		k := n - as.head - 1
		if k>=0 && k<len(as.src) { fmt.Fprintf(&sb, "%4d: %s\n", n, as.src[k]) }
	}
	return sb.String()
}

func (as *Assembly) parse_listing(fname string) error {
	f, e := os.Open(fname); if e!=nil { return e }
	defer f.Close()
	as.lines = make([]AsmInfo, len(as.src))
	for k := range as.lines { as.lines[k].Addr = -1 }
	scn := bufio.NewScanner(f)
	cur := -1
	for scn.Scan() {
		txt := strings.TrimRight(scn.Text(), " ")
		if m := lst_line_re.FindStringSubmatch(txt); m!=nil {
			n, _ := strconv.Atoi(m[1])
			cur = n - as.head - 1
			if cur<0 || cur>=len(as.src) { cur = -1; continue }
			addr, _ := strconv.ParseInt(m[2], 16, 32)
			as.lines[cur].Addr = int(addr)
			code := m[3]
			srcl := strings.TrimRight(as.src[cur], " ")
			if srcl!="" {
				if k := strings.LastIndex(code, srcl); k>=0 { code = code[:k] }
			}
			as.add_code(cur, code)
			as.add_label(cur)
			continue
		}
		if m := lst_cont_re.FindStringSubmatch(txt); m!=nil && cur>=0 {
			as.add_code(cur, m[2])
			continue
		}
		if !strings.HasPrefix(txt, " ") { cur = -1 }
	}
	return scn.Err()
}

func (as *Assembly) add_code(line int, code string) {
	for _, tok := range strings.Fields(code) {
		v, e := strconv.ParseInt(tok, 16, 32)
		if e!=nil { return }
		switch len(tok) {
		case 2: as.lines[line].Bytes++
		case 4:
			as.lines[line].Bytes += 2
			as.lines[line].Words = append(as.lines[line].Words, int(v))
		default: return
		}
	}
}

func (as *Assembly) add_label(line int) {
	m := label_re.FindStringSubmatch(as.src[line])
	if m==nil { return }
	as.syms[strings.ToLower(m[1])] = as.lines[line].Addr
}

// symbol returns the address of a label defined at the start of a line
func (as *Assembly) symbol(name string) (int, error) {
	a, ok := as.syms[strings.ToLower(name)]
	if !ok { return 0, fmt.Errorf("label %s not found", name) }
	return a, nil
}

func (img *Image) load_ihex(fname string) error {
	f, e := os.Open(fname); if e!=nil { return e }
	defer f.Close()
	scn := bufio.NewScanner(f)
	base := 0
	for scn.Scan() {
		l := strings.TrimSpace(scn.Text())
		if l=="" { continue }
		if l[0]!=':' || len(l)<11 { return fmt.Errorf("bad Intel hex line %q", l) }
		raw := make([]byte, (len(l)-1)/2)
		for k := range raw {
			v, e := strconv.ParseUint(l[1+2*k:3+2*k], 16, 8); if e!=nil { return fmt.Errorf("bad Intel hex line %q", l) }
			raw[k] = byte(v)
		}
		cnt := int(raw[0])
		addr := int(raw[1])<<8 | int(raw[2])
		switch raw[3] {
		case 0:
			for k := 0; k<cnt; k++ {
				a := base + addr + k
				if a>0xffff { return fmt.Errorf("program goes beyond 0xFFFF") }
				img.b[a] = raw[4+k]
				img.set[a] = true
			}
		case 1: return nil
		case 2: base = (int(raw[4])<<8 | int(raw[5])) << 4
		case 4: base = (int(raw[4])<<8 | int(raw[5])) << 16
		}
	}
	return scn.Err()
}

// overlay copies the assembled bytes onto img
func (img *Image) overlay(src *Image) {
	for k := range src.b {
		if src.set[k] { img.b[k] = src.b[k]; img.set[k] = true }
	}
}

func (img *Image) set_word(addr, v int) {
	img.b[addr&0xffff] = byte(v>>8)
	img.b[(addr+1)&0xffff] = byte(v)
	img.set[addr&0xffff] = true
	img.set[(addr+1)&0xffff] = true
}

func (img *Image) word(addr int) int {
	return int(img.b[addr&0xfffe])<<8 | int(img.b[(addr&0xfffe)+1])
}

// write_hex writes 32768 words for $readmemh, big-endian: even byte = high byte
func (img *Image) write_hex(fname string) error {
	var sb strings.Builder
	sb.Grow(5 * 32768)
	for k := 0; k<65536; k += 2 { fmt.Fprintf(&sb, "%02X%02X\n", img.b[k], img.b[k+1]) }
	return os.WriteFile(fname, []byte(sb.String()), 0644)
}

// parse_mem applies a memory entry written as hex bytes ("12 34") or words ("1234 5678")
func (img *Image) parse_mem(from int, data string) error {
	if from<0 || from>0xffff { return fmt.Errorf("wrong memory address %X", from) }
	for _, tok := range strings.Fields(strings.ReplaceAll(data, ",", " ")) {
		if len(tok)!=2 && len(tok)!=4 { return fmt.Errorf("memory data must be 2 or 4 hex digits, found %q", tok) }
		v, e := strconv.ParseUint(tok, 16, 16); if e!=nil { return fmt.Errorf("bad memory data %q", tok) }
		if len(tok)==4 {
			if from&1!=0 { return fmt.Errorf("word data %q at odd address %X", tok, from) }
			img.set_word(from, int(v))
			from += 2
		} else {
			img.b[from&0xffff] = byte(v)
			img.set[from&0xffff] = true
			from++
		}
	}
	return nil
}
