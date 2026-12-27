package main

import (
	"os"
	"os/exec"
)

func main() {
	for _, profile := range []string{"6801", "6802"} {
		cmd := exec.Command("jtframe", "ucode", "jt680x", profile)
		cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
		if err := cmd.Run(); err != nil {
			panic(err)
		}
	}
}
