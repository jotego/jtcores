/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// broken inputs come back as errors, not as process exits
func Test_Convert_broken_toml(t *testing.T) {
	root := t.TempDir()
	init_test_git(t, root)
	t.Setenv("JTROOT", root)
	t.Setenv("CORES", filepath.Join(root, "cores"))
	t.Setenv("JTFRAME", filepath.Join(root, "modules", "jtframe"))
	core_cfg := filepath.Join(root, "cores", "broken", "cfg")
	if e := os.MkdirAll(core_cfg, 0775); e != nil {
		t.Fatal(e)
	}
	macro_data := "CORENAME=JTBROKEN\nJTFRAME_WIDTH=320\nJTFRAME_HEIGHT=240\n"
	if e := os.WriteFile(filepath.Join(core_cfg, "macros.def"), []byte(macro_data), 0664); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(filepath.Join(core_cfg, "mame2mra.toml"), []byte("[global\nplatform=\"x\"\n"), 0664); e != nil {
		t.Fatal(e)
	}
	args := Args{Core: "broken", SkipROM: true, SkipPocket: true}
	if e := args.Convert(); e == nil || !strings.Contains(e.Error(), "while parsing TOML file") {
		t.Fatalf("expected a TOML error, got %v", e)
	}
}

func Test_Extract_broken_xml(t *testing.T) {
	if _, e := NewExtractor(filepath.Join(t.TempDir(), "absent.xml")); e == nil {
		t.Error("expected an error for a missing XML file")
	}
	fname := filepath.Join(t.TempDir(), "mame.xml")
	xml := `<mame build="0.280"><machine name="a" sourcefile="a.cpp"><rom name="x"></machine>`
	if e := os.WriteFile(fname, []byte(xml), 0664); e != nil {
		t.Fatal(e)
	}
	ex, e := NewExtractor(fname)
	if e != nil {
		t.Fatal(e)
	}
	defer ex.Close()
	if _, e := ex.Extract(ParseCfg{Sourcefile: []string{"a.cpp"}}); e == nil {
		t.Error("expected an XML syntax error")
	}
}

// an invalid ROM path stops the core with an error
func Test_check_rom_path(t *testing.T) {
	args := Args{Rom_path: filepath.Join(t.TempDir(), "absent"), Md5: true, SkipMRA: true}
	if e := args.check_rom_path(); e == nil || !strings.Contains(e.Error(), "is invalid") {
		t.Errorf("expected a ROM path error, got %v", e)
	}
}
