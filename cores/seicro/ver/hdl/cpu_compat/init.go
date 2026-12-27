package main

import (
	"os"
	"os/exec"
)

func main() {
	for _, args := range [][]string{
		{"ucode", "jt680x", "6801"},
		{"ucode", "jt680x", "../../../cores/seicro/ucode/seicro", "-o", "6802"},
	} {
		cmd := exec.Command("jtframe", args...)
		cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
		if err := cmd.Run(); err != nil {
			panic(err)
		}
	}
}
