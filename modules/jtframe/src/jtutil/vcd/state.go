/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package vcd

type SimState struct {
	data VCDData
}

type MAMEState struct {
	data  NameValue
	mask  NameValue
	alias mameAlias
	asm   string
}

type mameAlias map[string]*VCDSignal
type NameValue map[string]uint64

func (st MAMEState) validate(name string) bool {
	_, valid := st.data[name]
	return valid
}
