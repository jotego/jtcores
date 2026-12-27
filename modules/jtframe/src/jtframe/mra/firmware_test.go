/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"jotego/jtframe/xmlnode"
)

// A clone without its own firmware source uses its parent's, and the
// assembler leaves no files behind
func Test_custom_firmware_for_clone(t *testing.T) {
	tests := []struct {
		dev, tool, src, expected string
	}{
		{"i8751", "as31", "\t.org 0\n\tmov a,#0x12\n", "74 12"},
		{"8042", "asl", "\tcpu 8042\n\torg 0\n\tmov a,#12h\n", "23 12"},
	}
	for _, each := range tests {
		if _, e := exec.LookPath(each.tool); e != nil {
			t.Logf("skipping %s: %s not found", each.dev, each.tool)
			continue
		}
		fwdir, cwd := t.TempDir(), t.TempDir()
		src := filepath.Join(fwdir, "parent.s")
		if e := os.WriteFile(src, []byte(each.src), 0644); e != nil {
			t.Fatal(e)
		}
		t.Chdir(cwd)
		var reg_cfg RegCfg
		reg_cfg.Custom.Dev = each.dev
		machine := MachineXML{Name: "clone", Cloneof: "parent"}
		args := Args{firmware_dir: fwdir}
		p := xmlnode.MakeNode("rom")
		pos := 0
		if !parse_custom(&reg_cfg, &p, &machine, &pos, &args) {
			t.Fatalf("%s: the firmware was not assembled", each.dev)
		}
		part := p.Child("part")
		if part == nil || !strings.Contains(part.GetText(), each.expected) {
			t.Errorf("%s: wrong firmware\n%s", each.dev, p.Dump())
		}
		if pos != len(strings.Fields(part.GetText())) {
			t.Errorf("%s: position %d does not match the firmware length", each.dev, pos)
		}
		for _, dir := range []string{cwd, fwdir} {
			files, _ := os.ReadDir(dir)
			if dir == fwdir && len(files) == 1 {
				continue
			}
			if dir == cwd && len(files) == 0 {
				continue
			}
			names := make([]string, 0, len(files))
			for _, f := range files {
				names = append(names, f.Name())
			}
			t.Errorf("%s: files left in %s: %v", each.dev, dir, names)
		}
	}
}
