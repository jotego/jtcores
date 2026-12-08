package main

// Runs the bench negative controls (../stub/negative.sh) before the
// simulation. See README.md.

import (
	"os"
	"os/exec"
)

func main() {
	cmd := exec.Command("bash", "../stub/negative.sh")
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	if e := cmd.Run(); e!=nil { panic(e) }
}
