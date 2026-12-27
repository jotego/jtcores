package main

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"os/exec"
)

func main() {
	if err := exec.Command("jtframe", "ucode", "jt680x", "6802").Run(); err != nil {
		panic(err)
	}
	assertDigest(os.Getenv("JTROOT")+"/modules/jt680x/ucode/6301.yaml", "ba52650e2ea6be06a5a81741f722a3bdb60c223f6a052010eb23992218d910d5")
	assertDigest(os.Getenv("JTROOT")+"/modules/jt680x/ucode/680x.yaml", "5f10bd56dfd2ea0b16d73de3598007e76921de94f829bed88e3d23075e68400d")
	assertDigest(os.Getenv("JTROOT")+"/modules/jt680x/ucode/6801_bus.yaml", "0e0b026d8faecec6a6f6849a59f77fa6f27de97328b0993345cf1e101520303b")
	cmd := exec.Command("jtframe", "ucode", "jt680x", "6301", "--output", "6801")
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil {
		panic(err)
	}
	assertDigest("6801.uc", "445163a157db81389aa36da928bde9615943305547283ab64bd47614eafa83db")
	assertDigest("6801.vh", "4db054d3136243c976c7e42722cdfb2707642f1d8fed0adc745077a6c7947683")
	checkOtherProfile("6801", "4753399ca3f3d5e6c64d4ffd5bd6554e41603deb404841550fdf6549013236ea")
}

func checkOtherProfile(name, uc string) {
	cmd := exec.Command("jtframe", "ucode", "jt680x", name, "--output", "negative_profile")
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil { panic(err) }
	assertDigest("negative_profile.uc", uc)
	for _, path := range []string{"negative_profile.uc", "negative_profile.vh", "negative_profile_param.vh"} {
		if err := os.Remove(path); err != nil && !os.IsNotExist(err) { panic(err) }
	}
}

func assertDigest(path, expected string) {
	data, err := os.ReadFile(path)
	if err != nil { panic(err) }
	sum := sha256.Sum256(data)
	actual := hex.EncodeToString(sum[:])
	if actual != expected { panic(fmt.Sprintf("6301 profile generation mismatch for %s: got %s", path, actual)) }
}
