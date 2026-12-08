/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import (
	"io/fs"
	"jotego/jtframe/mra"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// MRA files use the MiSTer macros and dipsw.extra entries, and Pocket files
// the Pocket ones
func Test_mra_target_macros(t *testing.T) {
	if os.Getenv("JTFRAME_TEST_TARGET_CORE") != "" {
		mra_args = mra.Args{SkipROM: true, Rom_path: filepath.Join(os.Getenv("JTROOT"), "absent-roms")}
		if e := parse_cores([]string{"tgt"}); e != nil {
			t.Fatal(e)
		}
		return
	}
	root := t.TempDir()
	for _, args := range [][]string{{"init", root}, {"-C", root, "-c", "user.name=Test", "-c", "user.email=test@example.invalid", "commit", "--allow-empty", "-m", "fixture"}} {
		cmd := exec.Command("git", args...)
		for _, env := range os.Environ() {
			if !strings.HasPrefix(env, "GIT_") {
				cmd.Env = append(cmd.Env, env)
			}
		}
		if out, e := cmd.CombinedOutput(); e != nil {
			t.Fatalf("git: %v: %s", e, out)
		}
	}
	write := func(name, data string) {
		t.Helper()
		path := filepath.Join(root, name)
		if e := os.MkdirAll(filepath.Dir(path), 0775); e != nil {
			t.Fatal(e)
		}
		if e := os.WriteFile(path, []byte(data), 0664); e != nil {
			t.Fatal(e)
		}
	}
	write("cores/tgt/cfg/macros.def", "CORENAME=JTTGT\nJTFRAME_WIDTH=320\nJTFRAME_HEIGHT=240\nJTFRAME_LF_HW=9\nJTFRAME_LF_VW=8\n"+
		"[mister]\nJTFRAME_DIPBASE=24\n")
	write("cores/tgt/cfg/mame2mra.toml", `[parse]
sourcefile=["tgt.cpp"]
[dipsw]
extra=[
    { name="MisterDip", options="off,on", bits="16", target="mister" },
    { name="PocketDip", options="off,on", bits="17", target="pocket" },
    { name="BothDip", options="off,on", bits="18" },
]
[ROM]
order=["maincpu"]
`)
	write("doc/mame.xml", `<mame build="0.280"><machine name="tgt" sourcefile="tgt.cpp"><description>Target</description>`+
		`<rom name="code.bin" size="16" region="maincpu" offset="0"/><display width="320" height="240" rotate="0"/>`+
		`<dipswitch name="Lives" tag="DSW" mask="1"><dipvalue name="3" value="1" default="yes"/><dipvalue name="4" value="0"/></dipswitch>`+
		`</machine></mame>`)
	cmd := exec.Command(os.Args[0], "-test.run=^Test_mra_target_macros$")
	cmd.Env = append(os.Environ(), "JTFRAME_TEST_TARGET_CORE=1", "JTROOT="+root, "CORES="+filepath.Join(root, "cores"))
	if out, e := cmd.CombinedOutput(); e != nil {
		t.Fatalf("%v\n%s", e, out)
	}
	mra_data, e := os.ReadFile(filepath.Join(root, "release/mra/Target.mra"))
	if e != nil {
		t.Fatal(e)
	}
	mra_text := string(mra_data)
	for _, want := range []string{`base="24"`, "MisterDip", "BothDip"} {
		if !strings.Contains(mra_text, want) {
			t.Errorf("MRA lacks %s\n%s", want, mra_text)
		}
	}
	if strings.Contains(mra_text, "PocketDip") {
		t.Errorf("MRA has the Pocket DIP switch\n%s", mra_text)
	}
	pocket := ""
	filepath.WalkDir(filepath.Join(root, "release/pocket"), func(path string, d fs.DirEntry, e error) error {
		if e == nil && !d.IsDir() && strings.HasSuffix(path, ".json") {
			data, _ := os.ReadFile(path)
			pocket += string(data)
		}
		return nil
	})
	for _, want := range []string{"PocketDip", "BothDip"} {
		if !strings.Contains(pocket, want) {
			t.Errorf("Pocket JSON lacks %s", want)
		}
	}
	if strings.Contains(pocket, "MisterDip") {
		t.Error("Pocket JSON has the MiSTer DIP switch")
	}
}
