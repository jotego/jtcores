/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"encoding/xml"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
)

// Remove earlier versions of rejected assets even if the display title changed.
func delete_stale_patch_mras(rbf, folder string, rejected map[string]bool) error {
	if len(rejected) == 0 {
		return nil
	}
	root, err := filepath.EvalSymlinks(folder)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		return err
	}
	return filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if !entry.Type().IsRegular() || !strings.EqualFold(filepath.Ext(path), ".mra") {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		var metadata struct {
			XMLName xml.Name `xml:"misterromdescription"`
			MRA
		}
		if xml.Unmarshal(data, &metadata) != nil || !strings.EqualFold(metadata.Rbf, rbf) || !rejected[metadata.Setname] {
			return nil
		}
		if err := os.Remove(path); err != nil {
			return fmt.Errorf("cannot remove stale MRA %s: %w", path, err)
		}
		return nil
	})
}
