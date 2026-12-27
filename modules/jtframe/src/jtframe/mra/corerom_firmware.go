/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"fmt"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	"jotego/jtframe/common"
	. "jotego/jtframe/xmlnode"
)

func parse_custom(reg_cfg *RegCfg, p *XMLNode, machine *MachineXML, pos *int, args *Args) bool {
	if reg_cfg.Custom.Dev == "" {
		return false
	}
	bin, e := assemble_firmware(reg_cfg.Custom.Dev, machine, args.firmware_dir)
	if e != nil {
		log.Printf("jtframe mra: custom firmware for %s: %v\n", machine.Name, e)
		return false
	}
	*pos += len(bin)
	p.AddComment("Using custom firmware (no known dump)")
	node := p.AddNode("part")
	node.SetIndent()
	node.SetText(hexdump(bin, 16))
	return true
}

// assemble_firmware assembles the firmware source of the machine, or of its
// parent, in a temporary folder and returns the binary
func assemble_firmware(dev string, machine *MachineXML, firmware_dir string) ([]byte, error) {
	src, e := find_firmware_source(machine, firmware_dir)
	if e != nil {
		return nil, e
	}
	tmpdir, e := common.MkdirTemp("jtframe-firmware")
	if e != nil {
		return nil, e
	}
	defer os.RemoveAll(tmpdir)
	binname := filepath.Join(tmpdir, "firmware.bin")
	if dev == "i8751" {
		e = run_as31(src, binname)
	} else {
		e = run_asl(dev, src, binname)
	}
	if e != nil {
		return nil, e
	}
	return os.ReadFile(binname)
}

func find_firmware_source(machine *MachineXML, firmware_dir string) (string, error) {
	names := []string{machine.Name}
	if machine.Cloneof != "" {
		names = append(names, machine.Cloneof)
	}
	for _, name := range names {
		path := filepath.Join(firmware_dir, name+".s")
		if common.FileExists(path) {
			return path, nil
		}
	}
	return "", fmt.Errorf("cannot find %s.s in %s", strings.Join(names, ".s or "), firmware_dir)
}

func run_as31(src, binname string) error {
	cmd := exec.Command("as31", "-Fbin", "-O"+binname, src)
	cmd.Stdout = os.Stdout
	e := cmd.Run()
	if e != nil {
		return fmt.Errorf("as31 returned %w for %s", e, src)
	}
	return nil
}

func run_asl(dev, src, binname string) error {
	pname := strings.TrimSuffix(binname, ".bin") + ".p"
	e := exec.Command("asl", "-cpu", dev, "-o", pname, src).Run()
	if e != nil {
		return fmt.Errorf("asl returned %w for %s", e, src)
	}
	e = exec.Command("p2bin", pname, binname).Run()
	if e != nil {
		return fmt.Errorf("p2bin returned %w for %s", e, src)
	}
	return nil
}
