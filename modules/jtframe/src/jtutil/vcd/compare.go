/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package vcd

import (
	"errors"
	"fmt"
	"strings"
)

type CmpArgs struct {
	Verbose        bool
	Ignore_rst     bool
	Mismatch_n     int
	Time0a, Time0b uint64
}

type cmpData struct {
	file   *LnFile
	data   VCDData
	signal *VCDSignal
	resets []*VCDSignal
}

func in_reset(cmpd *cmpData) bool {
	for _, rst := range cmpd.resets {
		if rst.Value == 1 {
			return true
		}
	}
	return false
}

func mv_reset(cmpd *cmpData) {
	// ensure that we are in reset state
	for _, rst := range cmpd.resets {
		for rst.Value != 1 && cmpd.file.NextVCD(cmpd.data) {
		}
	}
	// next, come out of it
	for _, rst := range cmpd.resets {
		for rst.Value != 0 && cmpd.file.NextVCD(cmpd.data) {
		}
	}
}

func CompareAll(fnames []string, args CmpArgs) error {
	var c [2]cmpData
	for k, _ := range c {
		c[k].file = &LnFile{}
		if !strings.HasSuffix(fnames[k], ".vcd") {
			fnames[k] += ".vcd"
		}
		if e := c[k].file.Open(fnames[k]); e != nil {
			return e
		}
		defer c[k].file.Close()
		var e error
		if c[k].data, e = GetSignals(c[k].file); e != nil {
			return e
		}
		c[k].resets = c[k].data.GetAll("rst", false)
	}
	if c[0].resets != nil {
		fmt.Println("rst signals found")
	}
	pairs, e := match_signals(c, args.Verbose)
	if e != nil {
		return fmt.Errorf("cannot match these signals: %w", e)
	}
	// function to compare the two sets
	equal := func() (bool, string, uint64, uint64) {
		for ref, cmp := range pairs {
			if c[0].data[ref].Value != cmp.Value {
				// fmt.Printf("%s <--> %s\n", c[0].data[ref].FullName(), cmp.FullName())
				return false, cmp.FullName(), c[0].data[ref].Value, cmp.Value
			}
		}
		return true, "", 0, 0
	}
	c[0].file.MoveTo(c[0].data, args.Time0a)
	c[1].file.MoveTo(c[1].data, args.Time0b)
	// run through the VCD
	for c[0].file.NextVCD(c[0].data) {
		matched := false
		var offender string
		var v0, v1 uint64
		more := true
		t1 := c[1].file.time
		more = c[1].file.NextVCD(c[1].data)
		if args.Ignore_rst {
			if in_reset(&c[0]) || in_reset(&c[1]) {
				mv_reset(&c[0])
				mv_reset(&c[1])
			}
		}
		matched, offender, v0, v1 = equal()
		if !matched {
			fmt.Printf("Time %d (%s) and %d (%s): %s\t %X != %X\n",
				c[0].file.time, c[0].file.fname,
				t1, c[1].file.fname, offender,
				v0, v1)
			args.Mismatch_n--
			if args.Mismatch_n <= 0 {
				break
			}
		}
		if !more {
			fmt.Println("EOF")
			break
		}
	}
	return errors.Join(c[0].file.Err(), c[1].file.Err())
}

func match_signals(c [2]cmpData, verbose bool) (pairs map[string]*VCDSignal, e error) {
	pairs = make(map[string]*VCDSignal)
	unmatched := make([]*VCDSignal, 0, len(c[0].data))
	// find each signal pair in the other set
	for _, signal := range c[0].data {
		matched := c[1].data.Get(signal.FullName())
		if matched != nil {
			pairs[signal.Alias] = matched
		} else {
			all_with_same_name := c[1].data.GetAll(signal.Name, false)
			switch len(all_with_same_name) {
			case 1:
				{
					pairs[signal.Alias] = all_with_same_name[0]
					if verbose {
						fmt.Println("Partial match:", signal.FullName(), all_with_same_name[0].FullName())
					}
				}
			default:
				unmatched = append(unmatched, signal)
			}
		}
	}
	return pairs, format_unmatched_error(unmatched)
}

func format_unmatched_error(unmatched []*VCDSignal) error {
	if len(unmatched) == 0 {
		return nil
	}
	var sb strings.Builder
	first := true
	for _, signal := range unmatched {
		if !first {
			sb.WriteString(", ")
		}
		sb.WriteString(signal.FullName())
		first = false
	}
	return errors.New(sb.String())
}

// Compare prints the differences of one signal and returns how many it found
func Compare(fnames []string, sname string, args CmpArgs) (int, error) {
	d, _, e := cmpReadin(fnames, sname)
	if e != nil {
		return 0, e
	}
	defer d[0].file.Close()
	defer d[1].file.Close()
	mismatches := 0
	d0Names := []string{d[0].signal.Alias}
	d1Names := []string{d[1].signal.Alias}
	d[0].file.MoveTo(d[0].data, args.Time0a)
	d[1].file.MoveTo(d[1].data, args.Time0b)
	if args.Ignore_rst {
		for k := range len(d) {
			d[k].resets = d[k].data.GetAll("rst", false)
		}
		if d[0].resets != nil {
			fmt.Println("rst signals found")
		}
	}
	more := true
	for more {
		// advance both files, so neither lags at the end of the other
		more0 := d[0].file.NextChangeIn(d[0].data, d0Names)
		more1 := d[1].file.NextChangeIn(d[1].data, d1Names)
		more = more0 && more1
		if args.Ignore_rst {
			if in_reset(&d[0]) || in_reset(&d[1]) {
				mv_reset(&d[0])
				mv_reset(&d[1])
			}
		}
		if d[0].signal.Value != d[1].signal.Value {
			mismatches++
			fmt.Printf("Mismatch at times %d (%s) and %d (%s)\n\t%X != %X\n",
				d[0].file.time, d[0].file.fname,
				d[1].file.time, d[1].file.fname,
				d[0].signal.Value, d[1].signal.Value)
			args.Mismatch_n--
			if args.Mismatch_n <= 0 {
				break
			}
		}
	}
	if mismatches == 0 {
		fmt.Println("No differences found")
	}
	return mismatches, errors.Join(d[0].file.Err(), d[1].file.Err())
}

// Open the VCD files, get the VCD signal information and
// find the required signal to compare. Caller must close the files
func cmpReadin(fnames []string, sname string) (c, r [2]cmpData, e error) {
	for k := range 2 {
		c[k].file = &LnFile{}
		if !strings.HasSuffix(fnames[k], ".vcd") {
			fnames[k] += ".vcd"
		}
		if e = c[k].file.Open(fnames[k]); e != nil {
			break
		}
		if c[k].data, e = GetSignals(c[k].file); e != nil {
			break
		}
		if c[k].signal, e = getOne(c[k], sname, true); e != nil {
			break
		}
		if r[k].signal, e = getOne(c[k], "rst", false); e != nil {
			break
		}
	}
	if e != nil {
		c[0].file.Close()
		if c[1].file != nil {
			c[1].file.Close()
		}
	}
	return c, r, e
}

func getOne(cd cmpData, sname string, must bool) (*VCDSignal, error) {
	matchScope := strings.Index(sname, ".") > -1
	all := cd.data.GetAll(sname, matchScope)
	if all == nil {
		if must {
			return nil, fmt.Errorf("Cannot find any signal named %s in %s", sname, cd.file.fname)
		}
		return nil, nil
	}
	if len(all) > 1 {
		var sb strings.Builder
		for _, k := range all {
			sb.WriteString("\n\t " + k.Name)
		}
		return nil, fmt.Errorf("Found multiple signals named similarly to %s%s\nPlease specify the name better", sname, sb.String())
	}
	fmt.Println("Found", all[0].FullName(), "in", cd.file.fname)
	return all[0], nil
}
