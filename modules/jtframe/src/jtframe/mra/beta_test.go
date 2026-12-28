/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"crypto/md5"
	"fmt"
	"hash/crc32"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"jotego/jtframe/betas"
)

func Test_beta_key_checksums(t *testing.T) {
	root := t.TempDir()
	init_test_git(t, root)
	t.Setenv("JTROOT", root)
	t.Setenv("JTUTIL", root)
	t.Setenv("CORES", filepath.Join(root, "cores"))
	t.Setenv("JTFRAME", filepath.Join(root, "modules", "jtframe"))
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
	read := func(name string) string {
		t.Helper()
		data, e := os.ReadFile(filepath.Join(root, name))
		if e != nil {
			t.Fatal(e)
		}
		return string(data)
	}
	key := "0123456789abcdefghijklmnopqrstuv"
	write("beta.bin", key)
	write(".beta.yaml", "locked: [ mister, pocket ]\n")
	xml := "<mame build=\"0.280\">"
	for _, core := range []string{"locked", "free"} {
		write("cores/"+core+"/cfg/macros.def", "CORENAME=JT"+strings.ToUpper(core)+"\nJTFRAME_WIDTH=320\nJTFRAME_HEIGHT=240\n")
		write("cores/"+core+"/cfg/mame2mra.toml", fmt.Sprintf("[parse]\nsourcefile=[\"%s.cpp\"]\n[ROM]\norder=[\"maincpu\"]\n", core))
		xml += fmt.Sprintf(`<machine name="%[1]sgame" sourcefile="%[1]s.cpp"><description>%[1]sgame</description><rom name="code.bin" size="16" region="maincpu" offset="0"/><display width="320" height="240" rotate="0"/></machine>`, core)
	}
	write("doc/mame.xml", xml+"</mame>")
	betas.Init()
	t.Cleanup(func() {
		os.Setenv("JTROOT", t.TempDir())
		betas.Init()
	})
	for _, core := range []string{"locked", "free"} {
		args := Args{Core: core, SkipROM: true, Xml_path: filepath.Join(root, "doc/mame.xml"), Rom_path: root}
		if e := args.Convert(); e != nil {
			t.Fatal(e)
		}
	}
	md5sum := fmt.Sprintf("%x", md5.Sum([]byte(key)))
	crcsum := fmt.Sprintf("%x", crc32.ChecksumIEEE([]byte(key)))
	mra := read("release/mra/lockedgame.mra")
	for _, want := range []string{`zip="jtbeta.zip"`, `asm_md5="` + md5sum + `"`, `name="beta.bin"`, `crc="` + crcsum + `"`} {
		if !strings.Contains(mra, want) {
			t.Errorf("MRA is missing %s\n%s", want, mra)
		}
	}
	instance := read("release/pocket/raw/Assets/jtlocked/jotego.jtlocked/lockedgame.json")
	for _, want := range []string{`"filename": "beta.bin"`, `"md5": "` + md5sum + `"`} {
		if !strings.Contains(instance, want) {
			t.Errorf("Pocket instance is missing %s\n%s", want, instance)
		}
	}
	short_md5 := fmt.Sprintf("%x", md5.Sum([]byte(key[:4])))
	short_crc := fmt.Sprintf("%x", crc32.ChecksumIEEE([]byte(key[:4])))
	for _, leak := range []string{short_md5, short_crc} {
		if strings.Contains(mra+instance, leak) {
			t.Errorf("the checksum %s of the first four bytes was published", leak)
		}
	}
	free := read("release/mra/freegame.mra") + read("release/pocket/raw/Assets/jtfree/jotego.jtfree/freegame.json")
	if strings.Contains(free, "beta") {
		t.Errorf("a core out of beta asks for the key\n%s", free)
	}
}
