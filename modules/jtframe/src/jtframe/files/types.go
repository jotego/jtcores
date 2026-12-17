/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package files

import (
	"jotego/jtframe/macros"
)

type Args struct {
	Corename string // JT core
	Rel      bool
	Local    bool
	Format   string
	Target   string
	AddMacro string // More macros, separated by commas
	Discard  []string
}

type FileList struct {
	// parses the section "when" the macro is defined, or "unless" it is
	macros.MacroEnabled `yaml:",inline"`

	From string   `yaml:"from"`
	Get  []string `yaml:"get"`

	Ucode UcDesc `yaml:"ucode"`
}

type FileListGroup []FileList

type UcDesc struct {
	Src    string `yaml:"src"`
	Output string `yaml:"output"`
}

type JTFiles map[string]FileListGroup
