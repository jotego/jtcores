package cmd

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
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
		var got []string
		for _, p := range job.projects {
			got = append(got, p.Project)
		}
		if !reflect.DeepEqual(got, want) {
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

func TestSchematicIndex(t *testing.T) {
	folder := t.TempDir()
	write := func(name, content string) {
		t.Helper()
		if err := os.WriteFile(filepath.Join(folder, name), []byte(content), 0644); err != nil {
			t.Fatal(err)
		}
	}
	for _, name := range []string{"game", "board (2)", "unknown", "missing"} {
		write(name+".kicad_pro", "")
	}
	for _, name := range []string{"game", "board (2)", "unknown", "legacy_file"} {
		write(name+".pdf", "%PDF-1.6")
	}
	write("board (2).kicad_sch", "(kicad_sch (title_block (date \"2026\") (title \"Zócalo   \\\"A\\\"\")))")
	write("game.kicad_sch", "(kicad_sch (title_block (title \"ignored\")))")
	write("unknown.kicad_sch", "(kicad_sch (lib_symbols (title \"ignored\")))")
	job := schematic_export{jtbin: true, output: folder}
	manifest := filepath.Join(folder, "publish.yaml")
	data := []byte("- project: game.kicad_pro\n  title: Game | Board\n- board (2).kicad_pro\n- project: unknown.kicad_pro\n- missing.kicad_pro")
	projects, err := read_projects(manifest, data)
	if err != nil {
		t.Fatal(err)
	}
	job.projects = projects
	read := func() string {
		t.Helper()
		text, err := os.ReadFile(filepath.Join(folder, "README.md"))
		if err != nil {
			t.Fatal(err)
		}
		return string(text)
	}
	if err := job.write_index(); err != nil {
		t.Fatal(err)
	}
	expected := "| Game \\| Board | [game.pdf](game.pdf) |\n" +
		"| legacy file | [legacy\\_file.pdf](legacy_file.pdf) |\n" +
		"| unknown | [unknown.pdf](unknown.pdf) |\n" +
		"| Zócalo \"A\" | [board (2).pdf](board%20%282%29.pdf) |\n"
	if got := read(); !strings.HasSuffix(got, expected) || strings.Count(got, ".pdf)") != 4 {
		t.Fatal(got)
	}
	original := read()
	write("bad.pdf", "")
	if err := job.write_index(); err == nil || read() != original {
		t.Fatal("invalid PDF replaced the existing index")
	}
	for _, bad := range []string{"- project: game.kicad_pro\n  typo: title", "- title: missing", "- project: ../game.kicad_pro"} {
		if _, err := read_projects(manifest, []byte(bad)); err == nil {
			t.Errorf("accepted %q", bad)
		}
	}
}
