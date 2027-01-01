/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package files

import (
	"encoding/json"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"jotego/jtframe/macros"
)

func Test_parse_yaml_file_not_existing(t *testing.T) {
	fl := &file_list{}
	_, e := fl.parse_yaml_file("i_do_not_exist")
	if e == nil {
		t.Error("should have detected a non existing file")
	}
}

func Test_parse_yaml_file(t *testing.T) {
	fl := &file_list{}
	collected, e := fl.parse_yaml_file("testdata/here.yaml")
	if e != nil {
		t.Error(e)
	}
	if total := len(collected); total != 2 {
		t.Log(collected)
		t.Errorf("Expecting 2 files, found %d", total)
		return
	}
}

func Test_get_base_path(t *testing.T) {
	base, e := get_base_path("gng")
	if e != nil {
		t.Error(e)
	}
	if base != filepath.Join(os.Getenv("CORES"), "gng") {
		t.Error("Could not solve the path to gng core")
	}

	base, e = get_base_path("jtframe")
	if e != nil {
		t.Error(e)
	}
	if base != os.Getenv("JTFRAME") {
		t.Error("Could not solve the path to jtframe")
	}

	jt12, e := get_base_path("jt12")
	if e != nil {
		t.Error(e)
	}
	expected := filepath.Join(os.Getenv("MODULES"), "jt12")
	if jt12 != expected {
		t.Errorf("Wrong path to jt12")
		t.Log(jt12)
		t.Logf("Expected %s", expected)
	}

	base, e = get_base_path(".")
	if e != nil {
		t.Error(e)
	}
	if base != "." {
		t.Error("'dot' path incorrect")
	}
}

func Test_fill_defaults(t *testing.T) {
	full_entry := FileList{
		From: "contra",
		Get:  []string{"game.v"},
	}
	parse := fill_defaults(full_entry)
	if parse.From != full_entry.From || slices.Compare(parse.Get, full_entry.Get) != 0 {
		t.Error("Fully defined entry should not be modified")
	}
	partial_entry := FileList{
		From: "jt12/jt89",
	}
	parse = fill_defaults(partial_entry)
	if parse.From != "jt12/jt89" {
		t.Error("'use' path should not be modified")
	}
	if slices.Compare(parse.Get, []string{"files.yaml"}) != 0 {
		t.Error("Default entries are not filled")
	}
}

func Test_find_files_in_path(t *testing.T) {
	basepath := "jtframe"
	filelist := FileList{
		From: "cpu",
		Get:  []string{"game.v", "video.v", "files.yaml", "timing.sdc"},
	}
	foundpaths, e := find_files_in_path(basepath, filelist)
	if e != nil {
		t.Error(e)
	}
	if total := len(foundpaths); total != 4 {
		t.Errorf("Found %d paths, expected %d", total, len(filelist.Get))
	}
	for k, expected := range []string{
		"jtframe/hdl/cpu/game.v",
		"jtframe/hdl/cpu/video.v",
		"jtframe/cfg/cpu/files.yaml",
		"jtframe/syn/cpu/timing.sdc"} {
		if foundpaths[k] != expected {
			t.Errorf("Path was %s but should be %s", foundpaths[k], expected)
		}
	}
}

func Test_differences(t *testing.T) {
	cwd, e := os.Getwd()
	if e != nil {
		t.Error(e)
		t.FailNow()
	}
	set_a := []string{"files.go", "../files/types.go"}
	set_b := []string{"types.go", filepath.Join(cwd, "../files/files.go"), filepath.Join(cwd, "files_test.go")}
	set_diff := differences(set_a, set_b)
	if total := len(set_diff); total != 3 {
		t.Errorf("Expected 3 files, got %d", total)
		t.Log(set_diff)
	}
}

func Test_values_not_in_first(t *testing.T) {
	set_a := []string{"a", "b", "c"}
	set_b := []string{"d", "c", "e", "a"}
	set_diff := values_not_in_first(set_a, set_b)
	expected := []string{"d", "e"}
	make_paths_abs(expected)
	if slices.Compare(set_diff, expected) != 0 {
		t.Errorf("unexpected value")
		t.Log(set_diff)
	}
}

func Test_make_paths_abs(t *testing.T) {
	cwd, _ := os.Getwd()
	folder_name := filepath.Base(cwd)
	paths := []string{"a", cwd + "/../" + folder_name + "//b"}
	make_paths_abs(paths)
	if total := len(paths); total != 2 {
		t.Errorf("Expected 2 files, got %d", total)
	}
	if paths[0] != filepath.Join(cwd, "a") {
		t.Errorf("Unexpected path %s", paths[0])
	}
	if paths[1] != filepath.Join(cwd, "b") {
		t.Errorf("Unexpected path %s", paths[1])
	}
}

func Test_expand_references(t *testing.T) {
	fl := &file_list{}
	// no references
	new_paths, e := fl.expand_references("a.v")
	if e != nil {
		t.Error(e)
	}
	if len(new_paths) != 1 {
		t.Error("There are no references to expand")
	}
	if new_paths[0] != "a.v" {
		t.Error("Got a wrong answer")
		t.Log(new_paths)
	}
	// fl.parsed references
	fl.parsed = []string{"used.yaml"}
	new_paths, e = fl.expand_references(fl.parsed[0])
	if e != nil {
		t.Error(e)
	}
	if len(new_paths) != 0 {
		t.Error("There are no references to expand")
	}
}

func Test_unmarshall(t *testing.T) {
	yaml_text := `here:
  - get:
    - files.go
    - types.go
`
	jtfiles, e := unmarshall([]byte(yaml_text))
	if e != nil {
		t.Error(e)
	}
	if _, found := jtfiles["here"]; !found {
		t.Error("YAML unmarshall failed")
		return
	}
	contents := jtfiles["here"]
	if total := len(contents); total != 1 {
		t.Errorf("Expecting 1 entries in Get, found %d", total)
	}
	filelist := contents[0]
	if total := len(filelist.Get); total != 2 {
		t.Errorf("Expecting 2 entries in Get, found %d", total)
	}
}

func Test_find_paths(t *testing.T) {
	fl := &file_list{}
	const module = "jt007232"
	jtfile := JTFiles{
		module: nil,
	}
	filepaths, e := fl.find_paths(jtfile, nil)
	if e != nil {
		t.Error(e)
	}
	if len(filepaths) == 0 {
		t.Errorf("No path to %s", module)
	}
}

func Test_expand_glob(t *testing.T) {
	basepath := filepath.Join(os.Getenv("CORES"), "gng")
	glob := "*.v"
	filelist := FileList{
		Get: []string{glob},
	}
	expanded, e := expand_glob(basepath, filelist)
	if e != nil {
		t.Error(e)
	}
	if len(expanded) == 0 {
		t.Error("Empty expansion")
	}
	if slices.Contains(expanded, glob) {
		t.Error("GLOB expression not removed")
	}
}

func Test_validate(t *testing.T) {
	badlist := FileList{
		Get: []string{"goodname", "badfolder/name"},
	}
	e := validate(badlist)
	if e == nil {
		t.Error("bad list not detected as error")
	}
}

func Test_append_or_expand(t *testing.T) {
	fl := &file_list{}
	filepaths := []string{
		"a.v",
	}
	expand_file := "testdata/expand.yaml"
	newfiles := []string{
		"b.v",
		expand_file,
		"c.v",
	}
	expected := []string{
		"a.v",
		"b.v",
		filepath.Join(os.Getenv("JTFRAME"), "hdl", "jtframe_ff.v"),
		"c.v",
	}
	result, e := fl.append_or_expand(filepaths, newfiles)
	if e != nil {
		t.Error(e)
	}
	if slices.Compare(result, expected) != 0 {
		t.Error("wrong result")
		t.Log(result)
	}
	if !slices.Contains(fl.parsed, expand_file) {
		t.Error("Parsed file not kept")
	}
}

//	func Test_change_dir(t *testing.T) {
//		ref_file := "a/*"
//		matches := []string{ "/longpath/morepath/a/b", "/longpath/otherpath/a/c", }
//		expected := []string{ "a/b", "a/c", }
//		simple := change_dir(ref_file,matches)
//		if slices.Compare(matches,simple)!=0 {
//			t.Error("Paths not simplified correctly")
//			t.Log(simple)
//		}
//	}
//
// Two path aliases and a yaml file that lists a file that the other alias
// lists too. The result must not depend on map order and has no duplicates
func Test_parse_yaml_file_stable(t *testing.T) {
	fl := &file_list{}
	root := t.TempDir()
	t.Setenv("CORES", filepath.Join(root, "cores"))
	t.Setenv("MODULES", filepath.Join(root, "modules"))
	write := func(path, text string) {
		path = filepath.Join(root, path)
		if e := os.MkdirAll(filepath.Dir(path), 0775); e != nil {
			t.Fatal(e)
		}
		if e := os.WriteFile(path, []byte(text), 0664); e != nil {
			t.Fatal(e)
		}
	}
	write("cores/.keep", "")
	write("modules/moda/hdl/a.v", "")
	write("modules/moda/cfg/shared.yaml", "modb:\n  - get: [s.v]\n")
	write("modules/modb/hdl/s.v", "")
	write("modules/modb/hdl/t.v", "")
	write("modules/modc/hdl/c.v", "")
	write("b_first.yaml", "modb:\n  - get: [s.v, t.v]\nmodc:\n  - get: [c.v]\nmoda:\n  - get: [a.v, shared.yaml]\n")
	write("a_first.yaml", "moda:\n  - get: [a.v, shared.yaml]\nmodc:\n  - get: [c.v]\nmodb:\n  - get: [s.v, t.v]\n")
	path := func(alias, name string) string {
		return filepath.Join(root, "modules", alias, "hdl", name)
	}
	expected := map[string][]string{
		"b_first.yaml": {path("modb", "s.v"), path("modb", "t.v"), path("modc", "c.v"), path("moda", "a.v")},
		"a_first.yaml": {path("moda", "a.v"), path("modb", "s.v"), path("modc", "c.v"), path("modb", "t.v")},
	}
	for name, exp := range expected {
		for k := range 50 {
			fl.parsed = fl.parsed[:0]
			got, e := fl.parse_yaml_file(filepath.Join(root, name))
			if e != nil {
				t.Fatal(e)
			}
			if slices.Compare(got, exp) != 0 {
				t.Fatalf("%s, run %d:\ngot      %v\nexpected %v", name, k, got, exp)
			}
		}
	}
}

// files.qip with --rel joins the path after the assignment name
func Test_dump_qip_rel(t *testing.T) {
	fl := &file_list{}
	t.Chdir(t.TempDir())
	fl.args = Args{Rel: true}
	if e := fl.dump_qip([]string{"hdl/foo.v"}); e != nil {
		t.Fatal(e)
	}
	got, e := os.ReadFile("files.qip")
	if e != nil {
		t.Fatal(e)
	}
	expected := "set_global_assignment -name VERILOG_FILE [file join $::quartus(qip_path) hdl/foo.v]\n"
	if string(got) != expected {
		t.Errorf("got\n%sexpected\n%s", got, expected)
	}
}

// --macro definitions are applied with the .def files, so derived macros
// see them: JTFRAME_SDRAM96 doubles JTFRAME_MCLK
func Test_prepare_macros_command_line(t *testing.T) {
	fl := &file_list{}
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	fl.args = Args{Corename: "gng", Target: "mist", AddMacro: "JTFRAME_SDRAM96,CORENAME=OVR"}
	if e := fl.prepare_macros(); e != nil {
		t.Fatal(e)
	}
	if got := macros.Get("JTFRAME_MCLK"); got != "96000000" {
		t.Errorf("JTFRAME_MCLK=%s, expected 96000000", got)
	}
	if got := macros.Get("CORENAME"); got != "OVR" {
		t.Errorf("CORENAME=%s, expected OVR", got)
	}
}

func Test_unknown_key_rejected(t *testing.T) {
	_, e := unmarshall([]byte("jtframe:\n  - from: sdram\n    gets: [ a.v ]\n"))
	if e == nil || !strings.Contains(e.Error(), "field gets not found") {
		t.Errorf("unknown keys must be rejected by name, got %v", e)
	}
}

// broken files.yaml content is returned as an error
func Test_broken_files_yaml(t *testing.T) {
	fname := filepath.Join(t.TempDir(), "files.yaml")
	os.WriteFile(fname, []byte("jtframe:\n  - from: [\n"), 0644)
	fl := &file_list{}
	if _, e := fl.parse_yaml_file(fname); e == nil || !strings.Contains(e.Error(), "YAML error") {
		t.Errorf("Expected a YAML error, got %v", e)
	}
	fl.args.Format = "bad"
	if e := fl.dump_files(nil); e == nil {
		t.Error("Expected an unknown format error")
	}
	if e := Run(Args{Corename: "nosuchcore", Format: "sim"}); e == nil {
		t.Error("Expected Run to fail for a missing core")
	}
}

func Test_get_header_file(t *testing.T) {
	root := t.TempDir()
	t.Setenv("CORES", filepath.Join(root, "cores"))
	header_file := filepath.Join(root, "cores", "with", "hdl", "jtwith_header.v")
	if e := os.MkdirAll(filepath.Dir(header_file), 0775); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(header_file, nil, 0664); e != nil {
		t.Fatal(e)
	}
	for core, want := range map[string]string{"with": header_file, "without": ""} {
		fl := &file_list{args: Args{Corename: core}}
		if got := fl.get_header_file(); got != want {
			t.Errorf("%s: got %q, want %q", core, got, want)
		}
	}
}

func TestBoardSources(t *testing.T) {
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	for _, tc := range []struct {
		core, target string
	}{
		{"gng", "gamebub"},
		{"gng", "pocket"},
		{"mx5k", "mist"},
		{"mx5k", "mister"},
	} {
		t.Run(tc.core+"/"+tc.target, func(t *testing.T) {
			fl := file_list{args: Args{Corename: tc.core, Target: tc.target, Format: "syn"}}
			if err := fl.prepare_macros(); err != nil {
				t.Fatal(err)
			}
			files, err := fl.parse_yaml_file(filepath.Join(os.Getenv("JTFRAME"), "cfg", "files.yaml"))
			if err != nil {
				t.Fatal(err)
			}
			for i, path := range files {
				files[i] = filepath.Base(path)
			}
			for _, name := range []string{"jtframe_board.v", "jtframe_cheat.v", "jtframe_cheat_rom.v", "pauloBlaze.vhd"} {
				if !slices.Contains(files, name) {
					t.Errorf("missing %s", name)
				}
			}
		})
	}
}

func TestGamebubSynthesis(t *testing.T) {
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	t.Chdir(t.TempDir())
	fl := file_list{args: Args{
		Corename: "gng", Target: "gamebub", Format: "syn",
		AddMacro: "GAMEBUB_DIP=0x1234,PROBE=1", Discard: []string{"PROBE"},
	}}
	if err := fl.prepare_macros(); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"mem_ports.inc", "first.v", "second.sv", "first.sv"} {
		if err := os.WriteFile(name, []byte("// test\n"), 0644); err != nil {
			t.Fatal(err)
		}
	}
	if err := fl.dump_files([]string{"first.v"}); err != nil {
		t.Fatal(err)
	}
	for name, expected := range map[string]string{
		"rtl/first.sv":           "`include \"jtframe_defs.svh\"",
		"rtl/jtframe_defs.svh":   "`define GAMEBUB_DIP 'h1234",
		"metadata/settings.json": `"address": "0x00001004"`,
		"rtl/mem_ports.inc":      "// test",
		"rtl/modules/jtframe/hdl/inc/jtframe_game_instance.vh": "`GAMETOP",
	} {
		data, err := os.ReadFile(name)
		if err != nil || !strings.Contains(string(data), expected) || strings.Contains(string(data), "`define PROBE ") {
			t.Errorf("wrong %s, expected %q (%v)", name, expected, err)
		}
	}
	if data, err := os.ReadFile("metadata/files.json"); err != nil || strings.Contains(string(data), `"dip"`) {
		t.Errorf("explicit DIP override must disable the DIP file, got %s, %v", data, err)
	}
	if err := fl.dump_files([]string{"first.v", "first.sv"}); err == nil || !strings.Contains(err.Error(), "duplicate") {
		t.Fatalf("duplicate RTL: %v", err)
	}
	if _, err := os.Stat("rtl/first.sv"); err != nil {
		t.Fatal("failed generation lost previous output")
	}
	if err := fl.dump_files([]string{"second.sv"}); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat("rtl/first.sv"); !os.IsNotExist(err) {
		t.Error("stale source retained")
	}
	if err := os.Remove("rtl/jtframe_defs.svh"); err != nil {
		t.Fatal(err)
	}
	if err := fl.dump_files([]string{"first.v"}); err == nil || !strings.Contains(err.Error(), "unmanaged") {
		t.Errorf("unmanaged rtl should be preserved: %v", err)
	}
}

func TestGamebubRidersSources(t *testing.T) {
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	t.Chdir(t.TempDir())
	fl := file_list{args: Args{Corename: "riders", Target: "gamebub", Format: "syn"}}
	if err := fl.prepare_macros(); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"mem_ports.inc", "fx68k.sv", "microrom.mem", "nanorom.mem"} {
		if err := os.WriteFile(name, []byte("0\n"), 0644); err != nil {
			t.Fatal(err)
		}
	}
	if err := fl.dump_files([]string{"fx68k.sv"}); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"rtl/microrom.mem", "rtl/nanorom.mem"} {
		if _, err := os.Stat(name); err != nil {
			t.Fatal(err)
		}
	}
}

func TestGamebubTargetDefaults(t *testing.T) {
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	for _, tc := range []struct {
		core, clock, title, limit, dip string
		eeprom                         bool
	}{
		{"gng", "48000000", "Ghosts'n Goblins", "0x60000", "0xfffffbdf", false},
		{"riders", "48000000", "JTRIDERS", "0x710010", "0xffffffff", true},
		{"s18", "48000000", "JTS18", "0x1002020", "0xffffffff", false},
		{"nemsis", "49147727", "JTNEMSIS", "0x44204", "0xffffffff", false},
		{"outrun", "50347222", "Out Run", "0x29a110", "0xfffff9ff", false},
		{"s16b", "50347222", "JTS16B", "0x44a120", "0xffffffff", false},
		{"rungun", "96022727", "Run and Gun", "0x1140000", "0xffffff8f", true},
		{"cps2", "96022727", "JTCPS2", "0x2c42040", "0xffffffff", true},
	} {
		t.Run(tc.core, func(t *testing.T) {
			t.Chdir(t.TempDir())
			fl := file_list{args: Args{Corename: tc.core, Target: "gamebub", Format: "syn"}}
			if err := fl.prepare_macros(); err != nil {
				t.Fatal(err)
			}
			if got := macros.Get("JTFRAME_MCLK"); got != tc.clock {
				t.Fatalf("JTFRAME_MCLK = %q, want %q", got, tc.clock)
			}
			for name, content := range map[string]string{
				"mem_ports.inc": "", "jt8051.uc": "0101", "jt8051.vh": `$readmemb("jt8051.uc",rom);`,
				"z8002.uc": "0110", "jtz8000_ucode.v": `initial $readmemb("z8002.uc", rom);`,
				"jt539_regram.sv": "", "regseq.hex": "ab",
			} {
				if err := os.WriteFile(name, []byte(content), 0644); err != nil {
					t.Fatal(err)
				}
			}
			if err := fl.dump_files([]string{"jtz8000_ucode.v", "jt539_regram.sv"}); err != nil {
				t.Fatal(err)
			}
			for name, expected := range map[string]string{
				"rtl/jt8051.mem": "0101", "rtl/jt8051.vh": `$readmemb("jt8051.mem",rom);`, "rtl/regseq.hex": "ab",
				"rtl/z8002.mem": "0110", "rtl/jtz8000_ucode.sv": "`include \"jtframe_defs.svh\"\n" + `initial $readmemb("z8002.mem", rom);`,
			} {
				if got, err := os.ReadFile(name); err != nil || string(got) != expected {
					t.Fatalf("unexpected %s: %q, %v", name, got, err)
				}
			}
			if got := macros.Get("GAMEBUB_DIP"); got != tc.dip {
				t.Errorf("GAMEBUB_DIP = %q, want %q", got, tc.dip)
			}
			var core struct{ Metadata struct{ Name string } }
			var manifest struct {
				Files []struct {
					ID                int
					Filename, Address string
					Extensions        []string
					MaxSize           string `json:"max_size"`
					Dependent         bool   `json:"dependent_on_0"`
					ReadOnly          bool   `json:"read_only"`
					Optional          bool
				}
			}
			for name, out := range map[string]any{"core.json": &core, "files.json": &manifest} {
				raw, err := os.ReadFile(filepath.Join("metadata", name))
				if err != nil {
					t.Fatal(err)
				}
				if err := json.Unmarshal(raw, out); err != nil {
					t.Fatal(err)
				}
			}
			if core.Metadata.Name != tc.title {
				t.Errorf("title = %q, want %q", core.Metadata.Name, tc.title)
			}
			if len(manifest.Files) == 0 || manifest.Files[0].Address != "0x10000000" || manifest.Files[0].MaxSize != tc.limit {
				t.Errorf("files = %+v, want ROM limit %s", manifest.Files, tc.limit)
			}
			if _, err := os.Stat("metadata/default.ram"); !os.IsNotExist(err) {
				t.Error("packaged a fixed EEPROM in a shared core")
			}
			if macros.IsSet("GAMEBUB_NVRAM") != tc.eeprom {
				t.Errorf("wrong NVRAM support for %s", tc.core)
			}
			want := map[int][3]string{2: {"dip", "0x14000000", "0x8"}}
			if tc.core == "cps2" {
				want[1] = [3]string{"RAM", "0x16000000", "0x80"}
			} else if tc.eeprom {
				want[1] = [3]string{"RAM", "0x12000000", "0x80"}
			}
			if len(manifest.Files) != len(want)+1 {
				t.Fatalf("unexpected files: %+v", manifest.Files)
			}
			for _, file := range manifest.Files[1:] {
				expected, ok := want[file.ID]
				if !ok || !file.Dependent || !file.ReadOnly || !file.Optional || file.Filename != "" ||
					!slices.Equal(file.Extensions, []string{expected[0]}) || file.Address != expected[1] || file.MaxSize != expected[2] {
					t.Errorf("unexpected dependent file: %+v", file)
				}
				delete(want, file.ID)
			}
		})
	}
}
