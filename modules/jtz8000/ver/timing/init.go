package main

// Generates the bench data (gen/) and the microcode with jtz8000test prepare,
// with -strict (every form needs a test). See modules/jtz8000/ver/z8002/README.md

import (
	"os"
	"os/exec"
	"path/filepath"
)

func main() {
	wd, e := os.Getwd(); if e!=nil { panic(e) }
	os.RemoveAll(filepath.Join(wd, "gen"))
	cmd := exec.Command("go", "run", ".", "prepare", "-strict", "-o", filepath.Join(wd, "gen"), "timing")
	cmd.Dir = filepath.Join(os.Getenv("JTROOT"), "modules/jtz8000/testgen")
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	if e := cmd.Run(); e!=nil { panic(e) }
}
