// SPDX-License-Identifier: GPL-3.0-or-later

package mra

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"

	"jotego/jtframe/macros"
)

func TestCoreROMInfoFromMRA(t *testing.T) {
	root := t.TempDir()
	t.Setenv("JTROOT", root)
	t.Setenv("CORES", filepath.Join(root, "cores"))
	t.Cleanup(macros.Backup())
	macros.MakeFromMap(map[string]string{"JTFRAME_HEADER": "16", "JTFRAME_IOCTL_RD": "128"})
	write := func(name, data string) {
		t.Helper()
		path := filepath.Join(root, name)
		if err := os.MkdirAll(filepath.Dir(path), 0755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(data), 0644); err != nil {
			t.Fatal(err)
		}
	}
	write("cores/board/cfg/mame2mra.toml", `[parse]
sourcefile=["board.cpp"]
skip.setnames=["disabled"]
debug.setnames=["prototype"]
[ROM]
regions=[{name="maincpu", no_offset=true}]
order=["maincpu"]
nvram={defaults=[{machine="alpha", data="01 02 03 04"}]}
`)
	machine := func(name string, size int) string {
		return fmt.Sprintf(`<machine name="%s" sourcefile="board.cpp"><description>%s</description><rom name="code" region="maincpu" offset="0" size="%d"/></machine>`, name, name, size)
	}
	check := func(want CoreROMInfo) {
		t.Helper()
		got, err := ReadCoreROMInfo("board")
		if err != nil || got != want {
			t.Fatalf("got %+v, %v, want %+v", got, err, want)
		}
	}
	write("doc/mame.xml", "<mame>"+machine("alpha", 128)+machine("disabled", 512)+machine("prototype", 512)+"</mame>")
	check(CoreROMInfo{Name: "alpha", DIPDefaults: "ffff", ROMSize: 144, NVRAMSize: 4})
	// custom.xml replaces alpha. The two main games share a single package.
	write("doc/custom.xml", "<mame>"+machine("beta", 64)+machine("alpha", 32)+"</mame>")
	write("cores/board/cfg/alpha.nvm", "12345678")
	check(CoreROMInfo{ROMSize: 80, NVRAMSize: 8})
	write("doc/custom.xml", "<mame>"+machine("alpha", 32)+machine("beta", 64)+"</mame>")
	check(CoreROMInfo{ROMSize: 80, NVRAMSize: 8})
}
