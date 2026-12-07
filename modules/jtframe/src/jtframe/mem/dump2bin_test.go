/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mem

import (
	"bytes"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func make_test_dump2bin(t *testing.T, buses ...IoctlBus) (script, simdir string) {
	t.Helper()
	jtframe, e := filepath.Abs(filepath.Join("..", "..", ".."))
	if e != nil {
		t.Fatal(e)
	}
	cores := t.TempDir()
	t.Setenv("JTFRAME", jtframe)
	t.Setenv("CORES", cores)
	var cfg MemConfig
	skip := 0
	for k, bus := range buses {
		bus.SkipBlocks = skip
		skip += bus.Blocks
		cfg.Ioctl.Buses[k] = bus
	}
	cfg.Ioctl.SkipAll = skip
	if e := make_dump2bin("test", &cfg); e != nil {
		t.Fatal(e)
	}
	script = filepath.Join(cores, "test", "ver", "game", "dump2bin.sh")
	simdir = filepath.Join(cores, "test", "ver", "test")
	if e := os.MkdirAll(simdir, 0755); e != nil {
		t.Fatal(e)
	}
	return script, simdir
}

func run_test_dump2bin(t *testing.T, script, simdir string, args ...string) {
	t.Helper()
	cmd := exec.Command(script, args...)
	cmd.Dir = simdir
	if out, e := cmd.CombinedOutput(); e != nil {
		t.Fatalf("%s failed: %v\n%s", script, e, out)
	}
}

func write_test_file(t *testing.T, path string, data []byte) {
	t.Helper()
	if e := os.WriteFile(path, data, 0644); e != nil {
		t.Fatal(e)
	}
}

func make_test_mra_nvram(t *testing.T, simdir string, data []byte) string {
	t.Helper()
	mra_nvram := filepath.Join(t.TempDir(), "GAME.RAM")
	write_test_file(t, mra_nvram, data)
	if e := os.Symlink(mra_nvram, filepath.Join(simdir, "nvram.bin")); e != nil {
		t.Fatal(e)
	}
	return mra_nvram
}

func Test_dump2bin_delete_keeps_mra_nvram_link(t *testing.T) {
	script, simdir := make_test_dump2bin(t,
		IoctlBus{Name: "nvram", DW: 8, Blocks: 2},
		IoctlBus{Name: "pal", DW: 16, Blocks: 1},
	)
	mra_nvram := make_test_mra_nvram(t, simdir, []byte("mra nvram"))
	for _, name := range []string{"pal.bin", "pal_hi.bin", "pal_lo.bin", "rest.bin"} {
		write_test_file(t, filepath.Join(simdir, name), []byte("scene"))
	}

	run_test_dump2bin(t, script, simdir, "--delete")

	target, e := os.Readlink(filepath.Join(simdir, "nvram.bin"))
	if e != nil {
		t.Fatalf("nvram.bin link was removed: %v", e)
	}
	if target != mra_nvram {
		t.Fatalf("nvram.bin points to %s, expected %s", target, mra_nvram)
	}
	for _, name := range []string{"pal.bin", "pal_hi.bin", "pal_lo.bin", "rest.bin"} {
		if _, e := os.Lstat(filepath.Join(simdir, name)); !os.IsNotExist(e) {
			t.Errorf("%s was not deleted", name)
		}
	}
}

func Test_dump2bin_scene_replaces_mra_nvram_link(t *testing.T) {
	script, simdir := make_test_dump2bin(t,
		IoctlBus{Name: "nvram", DW: 8, Blocks: 1},
	)
	mra_data := []byte("mra nvram")
	mra_nvram := make_test_mra_nvram(t, simdir, mra_data)
	dump := make([]byte, 64+16)
	for k := range dump {
		dump[k] = byte(k)
	}
	write_test_file(t, filepath.Join(simdir, "dump.bin"), dump)

	run_test_dump2bin(t, script, simdir, "dump.bin")

	nvram := filepath.Join(simdir, "nvram.bin")
	info, e := os.Lstat(nvram)
	if e != nil {
		t.Fatal(e)
	}
	if info.Mode()&os.ModeSymlink != 0 {
		t.Fatal("nvram.bin is still a link after the scene split")
	}
	got, _ := os.ReadFile(nvram)
	if !bytes.Equal(got, dump[:64]) {
		t.Errorf("nvram.bin does not hold the scene NVRAM")
	}
	got, _ = os.ReadFile(mra_nvram)
	if !bytes.Equal(got, mra_data) {
		t.Errorf("the scene split overwrote the MRA NVRAM file")
	}

	run_test_dump2bin(t, script, simdir, "--delete")
	if _, e := os.Lstat(nvram); !os.IsNotExist(e) {
		t.Errorf("the scene nvram.bin was not deleted")
	}
}
