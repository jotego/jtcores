package main

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"os/exec"
	"strings"
)

func main() {
	assertDigest(os.Getenv("JTROOT")+"/modules/jt680x/ucode/6801.yaml", "0f95d0bb1328294389cdc4fe3f26b5192e24753d87577785389053eee4b9429f")
	assertDigest(os.Getenv("JTROOT")+"/modules/jt680x/ucode/680x.yaml", "257e2b05d3d6ee89137a799d84c0f5587f38dbee98f598ffb4de1f08b95f8e63")
	cmd := exec.Command("jtframe", "ucode", "jt680x", "6801", "--output", "6801")
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil {
		panic(err)
	}
	assertDigest("6801.uc", "4753399ca3f3d5e6c64d4ffd5bd6554e41603deb404841550fdf6549013236ea")
	assertDigest("6801.vh", "a9ae7e338dfbef7c932dc05344bdd9acd9590956a907d4c1313c67a7d8439fc1")
	checkOtherProfile("6301", "445163a157db81389aa36da928bde9615943305547283ab64bd47614eafa83db")
	// Icarus rejects the existing ctrl source's implicit-net uses because the
	// generated include precedes declarations. Keep a suite-local equivalent
	// with declarations moved above the includes; control logic remains verbatim.
	path := os.Getenv("JTROOT") + "/modules/jt680x/hdl/jt680x_ctrl.v"
	src, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	text := string(src)
	if sum := sha256.Sum256(src); hex.EncodeToString(sum[:]) != "5c6bfeab1f716fc3917d660ef24134d4ecd14e1abfcfe8f2111ab6d72c3befa6" {
		panic("jt680x_ctrl.v changed; re-audit the Icarus declaration-order adapter")
	}
	decl := "wire [4:0] jsr_sel;\nreg  [2:0] iv_sel;\nwire       halt, swi, ni, still;\nreg        nmi_l, pendng;\n"
	includes := "`include \"6801_param.vh\"\n`include \"6801.vh\"\n"
	if strings.Count(text, decl) != 1 || strings.Count(text, includes) != 1 {
		panic("jt680x_ctrl.v adapter anchors must each occur exactly once")
	}
	text = strings.Replace(text, decl, "", 1)
	text = strings.Replace(text, includes, decl+includes, 1)
	if strings.Replace(text, decl+includes+"\n", includes+"\n"+decl, 1) != string(src) {
		panic("jt680x_ctrl.v adapter is not a declaration-only relocation")
	}
	if err := os.WriteFile("jt680x_ctrl_sim.rtl", []byte(text), 0644); err != nil {
		panic(err)
	}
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
	if actual != expected { panic(fmt.Sprintf("6801 profile generation mismatch for %s: got %s", path, actual)) }
}
