package cmd

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func small_test_file(t *testing.T, name string, data []byte) string {
	if e := os.MkdirAll(filepath.Dir(name), 0755); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(name, data, 0644); e != nil {
		t.Fatal(e)
	}
	return name
}

func TestDelay_writes_the_whole_file(t *testing.T) {
	dir := t.TempDir()
	t.Chdir(dir)
	var vcd strings.Builder
	for k := 0; k < 2000; k++ {
		vcd.WriteString("#0\nb1010 !\n")
	}
	small_test_file(t, filepath.Join(dir, "debug.vcd"), []byte(vcd.String()))
	runDelay()
	got, e := os.ReadFile(filepath.Join(dir, "delayed.vcd"))
	if e != nil {
		t.Fatal(e)
	}
	if string(got) != vcd.String() {
		t.Fatalf("delayed.vcd has %d bytes, want %d", len(got), vcd.Len())
	}
}

func TestCompare_returns_match_errors(t *testing.T) {
	dir := t.TempDir()
	header := "$scope module TOP $end\n$var wire 1 ! %s $end\n$upscope $end\n$enddefinitions $end\n#0\n$dumpvars\n0!\n$end\n"
	a := small_test_file(t, filepath.Join(dir, "a.vcd"), []byte(strings.Replace(header, "%s", "x", 1)))
	b := small_test_file(t, filepath.Join(dir, "b.vcd"), []byte(strings.Replace(header, "%s", "y", 1)))
	if e := compareCmd.RunE(compareCmd, []string{a, b}); e == nil {
		t.Fatal("unmatched signals did not fail")
	}
}
