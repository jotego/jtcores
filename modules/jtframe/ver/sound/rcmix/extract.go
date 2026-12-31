package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

func main() {
	cwd, err := os.Getwd()
	if err != nil {
		panic(err)
	}
	core := filepath.Base(filepath.Dir(filepath.Dir(cwd)))
	dir, err := os.MkdirTemp("", core+"-audio-")
	if err != nil {
		panic(err)
	}
	defer os.RemoveAll(dir)
	cmd := exec.Command("jtframe", "mem", core, "-t", "mister", "--local")
	cmd.Dir = dir
	if out, err := cmd.CombinedOutput(); err != nil {
		panic(fmt.Sprintf("jtframe mem failed: %v\n%s", err, out))
	}
	data, err := os.ReadFile(filepath.Join(dir, "jt"+core+"_game_sdram.v"))
	if err != nil {
		panic(err)
	}
	const start = "jtframe_rcmix #("
	_, body, found := strings.Cut(string(data), start)
	mixer, _, closed := strings.Cut(body, "\n);")
	if !found || !closed || !strings.Contains(mixer, "u_rcmix(") {
		panic("missing " + core + " mixer")
	}
	source := start + strings.Replace(mixer, "u_rcmix(", "uut(", 1) + "\n);\n"
	if err := os.WriteFile("mixer.vh", []byte(source), 0644); err != nil {
		panic(err)
	}
}
