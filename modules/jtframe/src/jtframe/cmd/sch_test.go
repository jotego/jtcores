package cmd

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func TestSchematicSelection(t *testing.T) {
	root := t.TempDir()
	t.Setenv("CORES", root)
	dir := filepath.Join(root, "game", "sch")
	if err := os.MkdirAll(filepath.Join(dir, "board"), 0755); err != nil {
		t.Fatal(err)
	}
	write := func(name, data string) string {
		t.Helper()
		path := filepath.Join(dir, name)
		if err := os.WriteFile(path, []byte(data), 0644); err != nil {
			t.Fatal(err)
		}
		return path
	}
	cpu := write("board/cpu.kicad_pro", "")
	game := write("board/game.kicad_pro", "")
	check := func(git bool, want ...string) {
		t.Helper()
		job := schematic_export{jtbin: git}
		if err := job.collect(nil); err != nil {
			t.Fatal(err)
		}
		if !reflect.DeepEqual(job.projects, want) {
			t.Fatalf("got %v, want %v", job.projects, want)
		}
	}
	check(true, cpu, game)
	write("publish.yaml", "- board/game.kicad_pro\n")
	check(true, game)
	check(false, cpu, game)
	write("publish.yaml", "[]")
	check(true)
	for _, bad := range []string{"", "project: cpu", "- ../game.kicad_pro", "- missing.kicad_pro", "- board/game.kicad_sch", "- board/game.kicad_pro\n- board/game.kicad_pro"} {
		write("publish.yaml", bad)
		job := schematic_export{jtbin: true}
		if err := job.collect(nil); err == nil {
			t.Errorf("accepted %q", bad)
		}
	}
}

func TestSchematicDuplicateAndFailure(t *testing.T) {
	root := t.TempDir()
	t.Setenv("CORES", root)
	for _, core := range []string{"a", "b"} {
		dir := filepath.Join(root, core, "sch")
		if err := os.MkdirAll(dir, 0755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, "game.kicad_pro"), nil, 0644); err != nil {
			t.Fatal(err)
		}
	}
	job := schematic_export{jtbin: true, output: filepath.Join(root, "out")}
	if err := job.collect(nil); err == nil {
		t.Fatal("accepted duplicate output")
	}
	job.projects = nil
	if err := job.collect([]string{"a"}); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", root)
	if err := job.export(); err == nil {
		t.Fatal("ignored missing kicad-cli")
	}
}
