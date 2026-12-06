package cmd

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func TestLog2bin_last_address(t *testing.T) {
	dir := t.TempDir()
	t.Chdir(dir)
	log := small_test_file(t, filepath.Join(dir, "debug.log"), []byte("3FF=12\n400=34\n"))
	saved := flags
	defer func() { flags = saved }()
	flags.a0, flags.size, flags.fout = 0, 0x400, filepath.Join(dir, "debug.bin")
	log2bin(log2binCmd, []string{log})
	got, e := os.ReadFile(flags.fout)
	if e != nil {
		t.Fatal(e)
	}
	if len(got) != 0x400 || got[0x3FF] != 0x12 {
		t.Fatalf("unexpected output: %d bytes", len(got))
	}
}

func TestInputs_short_data(t *testing.T) {
	dir := t.TempDir()
	t.Chdir(dir)
	for _, data := range [][]byte{{}, {1}, {0, 1, 2}} {
		fname := small_test_file(t, filepath.Join(dir, "inputs.bin"), data)
		inputs_run(inputsCmd, []string{fname})
	}
}

func TestMRA_without_rom(t *testing.T) {
	jtbin := t.TempDir()
	t.Setenv("JTBIN", jtbin)
	small_test_file(t, filepath.Join(jtbin, "mra", "game.mra"),
		[]byte("<misterromdescription><name>Game</name><setname>game</setname><rbf>x</rbf></misterromdescription>"))
	main_only := false
	saved := mra_args.main_only
	mra_args.main_only = &main_only
	defer func() { mra_args.main_only = saved }()
	games, e := get_coregames(",")
	if e != nil {
		t.Fatal(e)
	}
	report_games(sort_cores(games), games, true)
}

func TestMD5_compare_without_rom(t *testing.T) {
	without := MRACollection{&MRA{Setname: "game"}}
	with := MRACollection{&MRA{Setname: "game", Rom: []MRAROM{{Md5: "abc"}}}}
	if diff := compare_md5(without, with); len(diff) != 1 {
		t.Fatalf("unexpected difference list %v", diff)
	}
}

func TestAudit_only_core_folders(t *testing.T) {
	cores := t.TempDir()
	t.Setenv("CORES", cores)
	small_test_file(t, filepath.Join(cores, "a", "cfg", "mem.yaml"), nil)
	small_test_file(t, filepath.Join(cores, "a", "ver", "b", "cfg", "mem.yaml"), nil)
	small_test_file(t, filepath.Join(cores, "c", "cfg", "macros.def"), nil)
	if got := get_valid_cores(); !reflect.DeepEqual(got, []string{"a"}) {
		t.Fatalf("got %v", got)
	}
}
