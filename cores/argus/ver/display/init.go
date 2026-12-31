package main

import (
	"os"
	"os/exec"
)

func main() {
	cmd := exec.Command("jtframe", "mmr", "argus")
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil {
		panic(err)
	}
	regs := make([]byte, 16)
	regs[2], regs[10], regs[15] = 0x5a, 0xa5, 0x80
	if err := os.WriteFile("rest.bin", regs, 0644); err != nil {
		panic(err)
	}
}
