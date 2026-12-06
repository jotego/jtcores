/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package ucode

import (
	"bytes"
	"fmt"
	"html/template"
	"jotego/jtframe/common"
	"math"
	"os"
	"slices"
	"sort"
	"strings"

	"github.com/Masterminds/sprig/v3"
)

func list_unames(code []string) []string {
	used := make(map[string]bool)
	all := make([]string, 0, 128)
	for _, each := range code {
		tokens := strings.SplitSeq(each, " ")
		for tk := range tokens {
			if _, fnd := used[tk]; fnd {
				continue
			}
			used[tk] = true
			all = append(all, tk)
		}
	}
	// Sort by suffixes
	// Warning: this comparator is not a strict weak order. It tests i and j
	// where it means i_ and j_, so the field layout of the generated ucode
	// depends on the sort implementation (Go 1.27 already changed it for 6801).
	// Do not change or modernize it without regenerating and testing on
	// hardware every ucode user: 6301, 65c02, 6805, deco222, 8051, 900h and
	// 6801. The fix is tracked in http://gitea.jotego.es/jotego/jtcores/issues/331
	sort.Slice(all, func(i, j int) bool {
		i_ := strings.Index(all[i], "_")
		j_ := strings.Index(all[j], "_")
		if i == -1 && j_ != -1 {
			return true
		}
		if i != -1 && j_ == -1 {
			return false
		}
		if i == -1 && j == -1 {
			return all[i] < all[j]
		}
		isu := all[i][i_+1:]
		jsu := all[j][j_+1:]
		if isu == jsu {
			return all[i] < all[j]
		}
		return isu < jsu
	})
	return all
}

func make_params(unames []string) ([]UcParam, error) {
	params := make([]UcParam, 0, 32)
next:
	for _, each := range unames {
		if each == "" {
			continue
		}
		tokens := strings.Split(each, "_")
		if len(tokens) == 1 {
			params = append(params, UcParam{Name: each})
			continue
		}
		for k, _ := range params {
			if tokens[1] == params[k].Name {
				if len(params[k].Values) == 0 {
					return nil, fmt.Errorf("Signal name %s used with and without a suffix after a _ character", tokens[1])
				}
				params[k].Values = append(params[k].Values, tokens[0])
				continue next
			}
		}
		params = append(params, UcParam{Name: tokens[1], Values: []string{tokens[0]}})
	}
	// clean up the ones with only one value
	for k, _ := range params {
		if len(params[k].Values) == 1 {
			params[k].Name = params[k].Values[0] + "_" + params[k].Name
			params[k].Values = nil
		}
		sort.Strings(params[k].Values)
	}
	// assign a position in the ucode word
	t := 0
	for k, _ := range params {
		params[k].Pos = t
		params[k].Bw = int(math.Max(math.Ceil(math.Log2(float64(1+len(params[k].Values)))), 1))
		t += params[k].Bw
	}
	return params, nil
}

func encode(line string, params []UcParam) (uint64, error) {
	var v uint64
next:
	for each := range strings.FieldsSeq(line) {
		for _, m := range params {
			if each == m.Name {
				v |= uint64(1) << m.Pos
				continue next
			}
			for k, prefix := range m.Values {
				if each == prefix+"_"+m.Name {
					v |= uint64(k+1) << m.Pos
					continue next
				}
			}
		}
		return 0, fmt.Errorf("Cannot find macro for %s!", each)
	}
	return v, nil
}

func dump_list(fname string, code []string, desc *UcDesc) error {
	f, e := os.Create(fname + ".lst")
	if e != nil {
		return e
	}
	defer f.Close()
	fs := fmt.Sprintf("%%0%dX\t%%s", int(math.Ceil(math.Log2(float64(len(code)))/4)))
	for k, each := range code {
		line := fmt.Sprintf(fs, k, each)
		if k&(desc.Cfg.EntryLen-1) == 0 {
			k2 := k / desc.Cfg.EntryLen
			fnd := false
			for _, each := range desc.Ops {
				if k2&each.Mask == each.Op {
					line = fmt.Sprintf("%-48s; %s", line, each.Name)
					fnd = true
					break
				}
			}
			if !fnd {
				for _, each := range desc.Chunks {
					if k2 == each.Start {
						line = fmt.Sprintf("%-48s; %s", line, each.Name)
						break
					}
				}
			}
		}
		if _, e = fmt.Fprintln(f, line); e != nil {
			return e
		}
	}
	return nil
}

func dump_gtkwave(params []UcParam) {
	for _, each := range params {
		if len(each.Values) < 3 {
			continue
		}
		var s strings.Builder
		fs := fmt.Sprintf("%%0%dX %%s\n", int(math.Ceil(float64(each.Bw)/4.0)))
		for k, v := range each.Values {
			s.WriteString(fmt.Sprintf(fs, k+1, v))
		}
		os.WriteFile(each.Name+".st", []byte(s.String()), 0644)
	}
}

func dump_ucode(fname string, params []UcParam, code []string) error {
	dw := params[len(params)-1].Pos + params[len(params)-1].Bw
	if dw > 64 {
		return fmt.Errorf("Cannot encode more than 64 bits per line. %d required.", dw)
	}
	fs := fmt.Sprintf("%%0%db\n", dw)
	var buf strings.Builder
	for _, each := range code {
		c, e := encode(each, params)
		if e != nil {
			return e
		}
		fmt.Fprintf(&buf, fs, c)
	}
	return os.WriteFile(fname+".uc", []byte(buf.String()), 0644)
}

func dump_ucrom_vh(fname string, latch bool, lenentry, lenuc int, params []UcParam, chunks []UcChunk, ext rom_ext) (e error) {
	context := struct {
		Dw, Aw   int
		EntryLen int
		Rom      string
		Latch    bool
		Ss       []UcParam
		Jsr      []UcChunk
		rom_ext
	}{
		Dw:       params[len(params)-1].Pos + params[len(params)-1].Bw,
		Aw:       int(math.Ceil(math.Log2(float64(lenuc)))),
		EntryLen: lenentry,
		Rom:      fname + ".uc",
		Latch:    latch,
		Ss:       params,
		Jsr:      make([]UcChunk, 0, len(chunks)),
		rom_ext:  ext,
	}
	// Create JSR entries only for the defined params
	var jsr *UcParam
	for k, _ := range params {
		if params[k].Name == "JSR" {
			jsr = &params[k]
			break
		}
	}

	for _, chunk := range chunks {
		if chunk.Name == "" || jsr == nil {
			continue
		}
		found := false
		name := strings.ToUpper(chunk.Name)
		if slices.Contains(jsr.Values, name) {
			found = true
		}
		if !found {
			continue
		}
		context.Jsr = append(context.Jsr, chunk)
	}

	tpath := common.FrameworkPath("src", "jtframe", "ucode", "ucode.vh")
	t, e := template.New("ucode.vh").Funcs(sprig.FuncMap()).ParseFiles(tpath)
	if e != nil {
		return e
	}
	var buffer bytes.Buffer
	e = t.Execute(&buffer, context)
	// Dump the file (even if there was an error)
	e2 := os.WriteFile(fname+".vh", buffer.Bytes(), 0644)
	if e2 != nil {
		return e2
	} else {
		return e
	}
}

func dump_param_vh(fname string, params []UcParam, seqa map[string]int, tw int, ext bool) (e error) {
	context := struct {
		Ext bool
		// values for bus signals
		Dw, Aw int
		Ss     []UcParam
		// entry points for chunks
		Tw   int
		Seqa map[string]int
	}{
		Ext:  ext,
		Ss:   params,
		Tw:   tw,
		Seqa: seqa,
	}
	// execute the template
	tpath := common.FrameworkPath("src", "jtframe", "ucode", "ucparam.vh")
	t, e := template.New("ucparam.vh").Funcs(sprig.FuncMap()).ParseFiles(tpath)
	if e != nil {
		return e
	}
	var buffer bytes.Buffer
	if e = t.Execute(&buffer, context); e != nil {
		return e
	}
	// Dump the file
	return os.WriteFile(fname+"_param.vh", buffer.Bytes(), 0644)
}
