// SPDX-License-Identifier: GPL-3.0-or-later

package files

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

// Diff paths are relative to the flat copy of the entry's sources. The
// original sources, which may belong to a submodule, are left intact.
func patch_sources(basepath, patchFile string, sources []string) ([]string, error) {
	dir := filepath.Join(CWD, "obj_dir", filepath.Base(basepath)+"-"+strings.TrimSuffix(filepath.Base(patchFile), filepath.Ext(patchFile)))
	if err := os.MkdirAll(dir, 0755); err != nil {
		return nil, err
	}
	copies := make([]string, 0, len(sources))
	for _, source := range sources {
		data, err := os.ReadFile(source)
		if err != nil {
			return nil, err
		}
		copyName := filepath.Join(dir, filepath.Base(source))
		if err := os.WriteFile(copyName, data, 0644); err != nil {
			return nil, err
		}
		copies = append(copies, copyName)
	}
	cmd := exec.Command("patch", "--batch", "--forward", "--fuzz=0", "-p1", "-i", patchFile)
	cmd.Dir = dir
	if output, err := cmd.CombinedOutput(); err != nil {
		return nil, fmt.Errorf("apply %s: %w\n%s", patchFile, err, output)
	}
	return copies, nil
}
