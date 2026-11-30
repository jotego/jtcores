package main

// Zilog cycle oracle: modules/jtz8000/ver/timing/zilog_cycles.csv

import (
	"encoding/csv"
	"fmt"
	"os"
	"strconv"
	"strings"
)

// FormKey identifies a form as forms.tsv does: MAME mnemonic and disassembly form
type FormKey struct {
	Mnem, Form string
}

func (k FormKey) String() string { return k.Mnem + "/" + k.Form }

// FormSet is the list of forms in the oracle
type FormSet struct {
	keys   []FormKey
	byform map[string][]FormKey
	has    map[FormKey]bool
}

// Row is one line of zilog_cycles.csv
type Row struct {
	Mnemonic, Operands, Mode, Size, Cond string
	Fixed, PerIter                       int
	IterVar                              string
	Key                                  FormKey
	Line                                 int
}

var csv_columns = []string{"mnemonic", "operands", "mode", "size", "condition", "cycles_fixed",
	"cycles_per_iter", "iter_var", "pdf_page", "source", "mame_mnemonic", "mame_form", "mame_cycles", "note"}

func load_oracle(fname string) ([]Row, *FormSet, error) {
	f, e := os.Open(fname); if e!=nil { return nil, nil, e }
	defer f.Close()
	recs, e := csv.NewReader(f).ReadAll(); if e!=nil { return nil, nil, fmt.Errorf("%s: %w", fname, e) }
	return parse_oracle(recs)
}

func parse_oracle(recs [][]string) ([]Row, *FormSet, error) {
	if len(recs)<2 { return nil, nil, fmt.Errorf("empty cycle table") }
	for k, c := range csv_columns {
		if k>=len(recs[0]) || recs[0][k]!=c { return nil, nil, fmt.Errorf("unexpected cycle table header %v", recs[0]) }
	}
	fs := &FormSet{byform: make(map[string][]FormKey), has: make(map[FormKey]bool)}
	var rows []Row
	for k, r := range recs[1:] {
		if len(r)!=len(csv_columns) { return nil, nil, fmt.Errorf("line %d: wrong number of fields", k+2) }
		row := Row{Mnemonic: r[0], Operands: r[1], Mode: r[2], Size: r[3], Cond: r[4], IterVar: r[7],
			Key: FormKey{r[10], r[11]}, Line: k+2}
		var e error
		row.Fixed, e = strconv.Atoi(r[5]); if e!=nil { return nil, nil, fmt.Errorf("line %d: bad cycles_fixed", k+2) }
		row.PerIter, e = strconv.Atoi(r[6]); if e!=nil { return nil, nil, fmt.Errorf("line %d: bad cycles_per_iter", k+2) }
		switch row.IterVar {
		case "-", "n", "max(n,1)":
		default: return nil, nil, fmt.Errorf("line %d: unknown iter_var %s", k+2, row.IterVar)
		}
		if row.IterVar=="-" && row.PerIter!=0 { return nil, nil, fmt.Errorf("line %d: per-iteration cycles without iter_var", k+2) }
		rows = append(rows, row)
		if row.Key.Mnem=="-" { continue }
		if !fs.has[row.Key] {
			fs.has[row.Key] = true
			fs.keys = append(fs.keys, row.Key)
			fs.byform[row.Key.Form] = append(fs.byform[row.Key.Form], row.Key)
		}
	}
	return rows, fs, nil
}

// is_special tells the RESET and NVI_ACK rows, which have no form
func (r Row) is_special() bool { return r.Key.Mnem=="-" }

// cycles returns the Zilog clock count for an iteration count n
func (r Row) cycles(n int) int {
	switch r.IterVar {
	case "n": return r.Fixed + r.PerIter*n
	case "max(n,1)":
		if n<1 { n = 1 }
		return r.Fixed + r.PerIter*n
	}
	return r.Fixed
}

func (r Row) id() string {
	if r.is_special() { return r.Mnemonic }
	return r.Key.String() + "|" + r.Cond
}

// resolve accepts "form" when the form is unique, or "mnemonic/form"
func (fs *FormSet) resolve(ref string) (FormKey, error) {
	ref = strings.TrimSpace(ref)
	if keys := fs.byform[ref]; len(keys)==1 { return keys[0], nil } else if len(keys)>1 {
		return FormKey{}, fmt.Errorf("form %q is ambiguous, write mnemonic/form", ref)
	}
	if k := strings.Index(ref, "/"); k>0 {
		key := FormKey{ref[:k], ref[k+1:]}
		if fs.has[key] { return key, nil }
	}
	return FormKey{}, fmt.Errorf("unknown form %q", ref)
}
