/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package ucode

import (
	"fmt"
	"regexp"
)

func calc_cycles(uaddr int, code []string, recurse bool, desc *UcDesc, was_ni *bool) (int, error) {
	re := regexp.MustCompile("([a-zA-Z][a-zA-Z0-9_]+)_JSR")
	ni := regexp.MustCompile(`\bNI|HALT\b`)
	sum := 0
	k0 := 0
	if was_ni == nil {
		aux := false
		was_ni = &aux
	}
	for k := uaddr; k < len(code) && !*was_ni; k++ {
		each := code[k]
		sum++
		k0++
		// fmt.Printf("%X %s\n",k,each)
		if ni.MatchString(each) {
			*was_ni = true
			break
		}
		jsr := re.FindStringSubmatch(each)
		if jsr != nil {
			if jsr[1] == "RET" {
				break
			}
			proc := desc.find_proc(jsr[1])
			if proc == -1 {
				return 0, fmt.Errorf("Cannot find microcode procedure %s", jsr[1])
			}
			sub, e := calc_cycles(desc.Chunks[proc].Start*desc.Cfg.EntryLen, code, true, desc, was_ni)
			if e != nil {
				return 0, e
			}
			if recurse {
				sum += sub
			}
		}
	}
	return sum, nil
}

func fix_cycles(code []string, desc *UcDesc, verbose bool) error {
	if verbose {
		fmt.Println("##### Cycle Count Analysis ######")
	}
	elen := desc.Cfg.EntryLen
	var ref, uaddr int
	fixone := func(op int) error {
		if desc.nopad[uaddr] {
			return nil
		}
		total, e := calc_cycles(uaddr, code, true, desc, nil) // including jsr calls
		if e != nil {
			return e
		}
		main, e := calc_cycles(uaddr, code, false, desc, nil) // only main body of the ucode chunk
		if e != nil {
			return e
		}
		delta := ref - total
		if main+delta > elen {
			if verbose {
				fmt.Printf("%02X: (%d-%d-%d) %d ", op, ref, total, main, delta)
			}
			delta = elen - main
			if verbose {
				fmt.Printf("-> %d\n", delta)
			}
		}

		if delta > 0 {
			for k := main - 1; k >= 0; k-- {
				code[uaddr+k+delta] = code[uaddr+k]
			}
			for k := 0; k < delta; k++ {
				code[uaddr+k] = ""
			}
		}
		return nil
	}
	for _, each := range desc.Chunks {
		if each.Name != "" && each.Cycles != 0 {
			ref = each.Cycles * desc.Cfg.CycleK
			uaddr = each.Start * elen
			if e := fixone(each.Start); e != nil {
				return e
			}
		}
	}
	for _, each := range desc.Ops {
		ref = each.Cycles * desc.Cfg.CycleK
		uaddr = each.Op * elen
		if e := fixone(each.Op); e != nil {
			return e
		}
	}
	return nil
}

func report_cycles(code []string, desc *UcDesc, verbose bool) (int, error) {
	bad := 0
	header := false
	for _, each := range desc.Ops {
		ref := each.Cycles * desc.Cfg.CycleK
		actual, e := calc_cycles(each.Op*desc.Cfg.EntryLen, code, true, desc, nil)
		if e != nil {
			return 0, e
		}
		if actual == ref && !desc.opts.Verbose {
			continue
		}
		if !header && verbose {
			fmt.Println("  Op code  | Spec | Core |")
			fmt.Println("-----------|------|------|")
			header = true
		}
		if verbose {
			fmt.Printf("%08s |  %02d  |  %02d  | ", each.Id(), ref, actual)
		}
		if actual < ref {
			if verbose {
				fmt.Printf("<")
			}
			bad++
		}
		if actual > ref {
			if verbose {
				fmt.Printf(">")
			}
			bad++
		}
		if verbose {
			fmt.Println()
		}
	}
	if bad != 0 && verbose {
		fmt.Printf("Warning: %d instructions are not cycle-accurate\n", bad)
	}
	return bad, nil
}
