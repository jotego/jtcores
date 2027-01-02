/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package ucode

import (
	"errors"
	"fmt"
	"strings"
)

func check_mnemos(desc *UcDesc, verbose bool) error {
	free, e := check_duplicated(desc, verbose)
	if e != nil {
		return e
	}
	chunk_templates(desc) // expand the chunk templates
	if e = assign_auto(desc, free, verbose); e != nil {
		return e
	}
	return check_missing_mnemos(desc)
}

func assign_auto(desc *UcDesc, free []int, verbose bool) error {
	if desc.Cfg.Auto.Max <= desc.Cfg.Auto.Min {
		return nil
	} // automatic addressing is disabled
	var u int
	header := false
	fixed := make(map[int]bool) // entries of procedures placed by hand
	for _, each := range desc.Chunks {
		if each.Name != "" && each.NoAuto && each.Start >= 0 {
			fixed[each.Start] = true
		}
	}
	for k, _ := range desc.Chunks {
		each := &desc.Chunks[k]
		if each.Name != "" && !each.NoAuto && each.Name != desc.Cfg.BusError {
			var addr int
			for {
				if u >= len(free) {
					return fmt.Errorf("Run out of unused codes while trying to assign an address to %s", each.Name)
				}
				addr = free[u]
				u++
				if addr >= desc.Cfg.Auto.Min && addr <= desc.Cfg.Auto.Max && !fixed[addr] {
					break
				}
			}
			each.Start = addr
			if verbose {
				if !header {
					header = true
					fmt.Printf("Autoplacement of procedures:\n")
				}
				fmt.Printf("%-12s placed at %02X\n", each.Name, addr)
			}
		}
	}
	return nil
}

func range_mask(entries int, op UcOp, f func(int)) {
	step := 1
	for (step & op.Mask) != 0 {
		step = step << 1
	}
	mmax := 0
	for k := 0; (1 << k) < entries; k++ {
		if ((1 << k) & op.Mask) == 0 {
			mmax = k
		}
	}
	mmax++
	// if verbose { fmt.Printf("%s (%X): Mask %X, step %X, Max %X\n", each.Name, each.Op, each.Mask, step, 1<<mmax) }
	for k := 0; k < (1 << mmax); k += step { // ideally, it should skip some sections but this is fast enough anyway
		f(op.Op | (k &^ op.Mask))
	}
}

func check_duplicated(desc *UcDesc, verbose bool) (free []int, e error) {
	// Duplicated chunks
	chnames := make(map[string]bool)
	for _, each := range desc.Chunks {
		if each.Name == "" {
			continue
		}
		_, f := chnames[each.Name]
		if f {
			return nil, fmt.Errorf("Duplicated ucode procedure with name %s. All names must be unique.", each.Name)
		}
		chnames[each.Name] = true
	}
	// Duplicated OPs
	entries := desc.Cfg.Entries
	used := make([]*UcOp, entries, entries)
	for opk, each := range desc.Ops {
		if each.Op > entries {
			fmt.Printf("Invalid OP code %X as it is larger than config.entries (%d)\n", each.Op, entries)
		}
		if each.Mask == 0 || each.Mask >= entries {
			desc.Ops[opk].Mask = entries - 1
			each.Mask = desc.Ops[opk].Mask
		}
		// scan all codes derived from the mask
		range_mask(entries, each, func(m int) {
			if used[m] == &desc.Ops[opk] || e != nil {
				return
			}
			if used[m] != nil {
				e = fmt.Errorf("OP %X (for %s) duplicated. It was used by %s (%X)", m, each.Name, used[m].Name, used[m].Op)
				return
			}
			if verbose {
				fmt.Printf("%X\n", m)
			}
			used[m] = &desc.Ops[opk]
		})
		if e != nil {
			return nil, e
		}
	}
	// return which OP values are not used
	free = make([]int, 0, entries)
	for k, _ := range used {
		if used[k] == nil {
			free = append(free, k)
		}
	}
	return free, nil
}

func check_missing_mnemos(desc *UcDesc) error {
	var missing []string
	for _, chunk := range desc.Chunks {
	next_chunk:
		for _, each := range chunk.Mnemo {
			for _, op := range desc.Ops {
				if each == op.Name {
					continue next_chunk
				}
			}
			missing = append(missing, "Missing OP definition for mnemonic "+each)
		}
	}
	if len(missing) > 0 {
		return errors.New(strings.Join(missing, "\n"))
	}
	return nil
}

func check_op_chunks(desc *UcDesc) error {
	for _, op := range desc.Ops {
		ref, err := find_chunk(op.Name, desc)
		if err != nil {
			return err
		}
		if ref == -1 {
			return fmt.Errorf("Missing ucode for %s (0x%x)", op.Name, op.Op)
		}
	}
	return nil
}
