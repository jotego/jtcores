/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package trace

import (
	"fmt"
	"jtutil/vcd"
)

type SimState struct {
	data vcd.VCDData
}

type MAMEState struct {
	data  NameValue
	mask  NameValue
	alias mameAlias
	asm   string
}

type mameAlias map[string]*vcd.VCDSignal
type NameValue map[string]uint64

func (st MAMEState) validate(name string) bool {
	_, valid := st.data[name]
	return valid
}

func (this *NameValue) show_diff(o NameValue) bool {
	if o == nil || len(o) == 0 || len(*this) == 0 {
		return true
	}
	cnt := 0
	diff := false
	for k, v := range *this {
		v2, f := o[k]
		if f && v != v2 {
			if k == "frame_cnt" {
				fmt.Printf("%s='d%d\t", k, v)
			} else {
				fmt.Printf("%s=%x\t", k, v)
			}
			cnt++
			if cnt == 8 {
				cnt = 0
				fmt.Print("\n")
			}
			diff = true
		}
	}
	if cnt != 0 {
		fmt.Printf("\n")
	}
	return diff
}

type bool_set struct {
	v   validator
	set map[string]bool
}

func (bset bool_set) Dump() {
	for k, each := range bset.set {
		if each {
			fmt.Printf("%s\n", k)
		}
	}
}

type validator interface {
	validate(name string) bool
}

func new_bool_set(v validator) *bool_set {
	return &bool_set{
		v:   v,
		set: make(map[string]bool),
	}
}

func (b *bool_set) Update(all_names ...string) {
	for _, name := range all_names {
		turnon := true
		if name[0] == '-' {
			turnon = false
			name = name[1:]
		}
		if !b.v.validate(name) {
			fmt.Printf("Couldn't find %s\n", name)
			continue
		}
		b.set[name] = turnon
	}
}

func (b *bool_set) Remove(all_names ...string) {
	for _, name := range all_names {
		b.set[name] = false
	}
}

func (b bool_set) IsSet(name string) bool {
	valid, _ := b.set[name]
	return valid
}
