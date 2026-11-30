package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

func main() {
	hdl := filepath.Join(os.Getenv("JTROOT"), "modules/fx68k/hdl")
	for _, name := range []string{"microrom.mem", "nanorom.mem"} {
		data, err := os.ReadFile(filepath.Join(hdl, name))
		if err != nil {
			panic(err)
		}
		if err := os.WriteFile(name, data, 0600); err != nil {
			panic(err)
		}
	}
	fxPath := filepath.Join(hdl, "verilator/fx68k.sv")
	fx, err := os.ReadFile(fxPath)
	if err != nil {
		panic(err)
	}
	const fxEnum = "tState <= wClk ? T0 : T1;"
	if strings.Count(string(fx), fxEnum) != 1 {
		panic("fx68k enum workaround no longer matches")
	}
	fxCopy := strings.Replace(string(fx), fxEnum, "begin if(wClk) tState <= T0; else tState <= T1; end", 1)
	if err := os.WriteFile("fx68k_iverilog.sv", []byte(fxCopy), 0600); err != nil {
		panic(err)
	}
	mainPath := filepath.Join(os.Getenv("JTROOT"), "cores/cps1/hdl/jtcps1_main.v")
	main, err := os.ReadFile(mainPath)
	if err != nil {
		panic(err)
	}
	mainText := string(main)
	late, early := "reg        last_LVBL;", "reg         dsn_dly;"
	if strings.Count(mainText, late) != 1 || strings.Count(mainText, early) != 1 {
		panic("jtcps1_main declaration workaround no longer matches")
	}
	mainText = strings.Replace(mainText, late, "", 1)
	mainText = strings.Replace(mainText, early, "reg         dsn_dly, last_LVBL;", 1)
	if err := os.WriteFile("jtcps1_main_iverilog.v", []byte(mainText), 0600); err != nil {
		panic(err)
	}
	writeBank0()
}

// bank0.vh: the mem.yaml parameters and the bank 0 instance of the wrapper that
// jtframe mem generates for SiDi128, with the work RAM erase disabled
func writeBank0() {
	tmp, err := os.MkdirTemp("", "tas_dtack")
	if err != nil {
		panic(err)
	}
	defer os.RemoveAll(tmp)
	cmd := exec.Command("jtframe", "mem", "cps1", "-t", "sidi128", "--local")
	cmd.Dir = tmp
	if out, err := cmd.CombinedOutput(); err != nil {
		panic(fmt.Sprintf("jtframe mem failed: %v\n%s", err, out))
	}
	wrapper, err := os.ReadFile(filepath.Join(tmp, "jtcps1_game_sdram.v"))
	if err != nil {
		panic(err)
	}
	text := string(wrapper)
	var params []string
	for _, line := range strings.Split(text, "\n") {
		if strings.HasPrefix(line, "parameter ") {
			params = append(params, line)
		}
	}
	start := strings.Index(text, "jtframe_ram1_")
	if start < 0 {
		panic("bank 0 instance not found in the generated wrapper")
	}
	end := strings.Index(text[start:], "\n);\n")
	if end < 0 {
		panic("end of the bank 0 instance not found in the generated wrapper")
	}
	bank0 := text[start : start+end+4]
	const tagRAM = "    .TAG_RAM(1),\n"
	if len(params) == 0 || !strings.Contains(bank0, ") u_bank0(") ||
		strings.Count(bank0, tagRAM) != 1 || strings.Contains(bank0, "SLOT0_ERASE") {
		panic("generated bank 0 instance no longer matches the SLOT0_ERASE(0) override")
	}
	bank0 = strings.Replace(bank0, tagRAM, tagRAM+"    .SLOT0_ERASE(0),\n", 1)
	out := "// written by init.go from jtframe mem cps1 -t sidi128\n" + strings.Join(params, "\n") + "\n\n" + bank0
	if err := os.WriteFile("bank0.vh", []byte(out), 0600); err != nil {
		panic(err)
	}
}
