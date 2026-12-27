/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"fmt"
	"strconv"
	"strings"
)

// split_patch_data expands the TOML-only ?? wildcard into ordinary MRA patches.
func split_patch_data(patch ROMPatch, fields []string) ([]ROMPatch, error) {
	var runs []ROMPatch
	start := 0
	emit := func(end int) {
		if end > start {
			run := patch
			run.Offset += start
			run.Data = strings.Join(fields[start:end], " ")
			runs = append(runs, run)
		}
	}
	for index, token := range fields {
		if token == "??" {
			emit(index)
			start = index + 1
			continue
		}
		if _, err := strconv.ParseUint(token, 16, 8); len(token) != 2 || err != nil {
			return nil, fmt.Errorf("invalid ROM patch byte %q at %#x", token, patch.Offset+index)
		}
	}
	emit(len(fields))
	return runs, nil
}

func (cfg *Mame2MRA) expand_sparse_patches() error {
	var expanded []ROMPatch
	for _, patch := range cfg.ROM.Patches {
		if !strings.ContainsRune(patch.Data, '?') {
			expanded = append(expanded, patch)
			continue
		}
		runs, err := split_patch_data(patch, strings.Fields(patch.Data))
		if err != nil {
			return err
		}
		expanded = append(expanded, runs...)
	}
	cfg.ROM.Patches = expanded
	return nil
}
