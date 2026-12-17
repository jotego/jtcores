// SPDX-License-Identifier: GPL-3.0-or-later

package files

import (
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"jotego/jtframe/cfgstr"
	"jotego/jtframe/common"
	"jotego/jtframe/macros"
	"jotego/jtframe/mra"
)

// Mill scans rtl/ recursively. Build a fresh tree so sources disabled by a
// macro or removed from files.yaml cannot leak into subsequent builds.
func dumpGamebub(core string, files []string) error {
	color, _ := strconv.Atoi(macros.Get("JTFRAME_COLORW"))
	mclk := macros.Get("JTFRAME_MCLK")
	if (mclk != "48000000" && mclk != "50312500") || color < 4 || color > 8 {
		return fmt.Errorf("Game Bub Rev 4 currently requires pll6000 or pll6293 and 4 to 8 bits per color")
	}
	for _, key := range []string{"JTFRAME_WIDTH", "JTFRAME_HEIGHT", "JTFRAME_RATE"} {
		if macros.Get(key) == "" {
			return fmt.Errorf("Game Bub video requires %s", key)
		}
	}
	limit, err := strconv.ParseUint(macros.Get("GAMEBUB_MAX_ROM"), 0, 32)
	if err != nil || limit == 0 || limit > 32<<20 {
		return fmt.Errorf("GAMEBUB_MAX_ROM must fit in the 32 MiB ROM window")
	}
	for _, key := range []string{
		"JTFRAME_SDRAM_LARGE", "JTFRAME_SDRAM_XL", "JTFRAME_SDRAM_CACHE",
		"JTFRAME_LF_BUFFER", "JTFRAME_MR_GAME_DDR", "JTFRAME_SRAM",
		"JTFRAME_SAVEGAME", "JTFRAME_CHEAT", "JTFRAME_GAME_UART",
		"JTFRAME_PADDLE", "JTFRAME_MOUSE", "JTFRAME_LIGHTGUN", "JTFRAME_SPINNER",
	} {
		if macros.IsSet(key) {
			return fmt.Errorf("Game Bub Rev 4 does not yet support %s", key)
		}
	}
	if set := macros.Get("GAMEBUB_NVRAM"); set != "" {
		cfg, err := mra.ParseTomlFile(core)
		if err != nil {
			return err
		}
		nv := mra.NvramData(&mra.MachineXML{Name: set}, cfg)
		if len(nv) == 0 || len(nv)%4 != 0 {
			return fmt.Errorf("invalid default NVRAM for %s", set)
		}
		if err = os.MkdirAll("metadata", 0755); err != nil {
			return err
		}
		if err = os.WriteFile("metadata/default.ram", nv, 0644); err != nil {
			return err
		}
	}
	work, err := os.MkdirTemp(".", ".jtframe-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(work)
	rtl := filepath.Join(work, "rtl")
	if err = os.Mkdir(rtl, 0755); err != nil {
		return err
	}
	if err = os.WriteFile(filepath.Join(rtl, "jtframe_defs.svh"), cfgstr.VerilogHeader(), 0644); err != nil {
		return err
	}
	for _, pattern := range []string{
		common.FrameworkPath("hdl", "inc", "*.inc"),
		common.FrameworkPath("hdl", "inc", "*.vh"),
		common.FrameworkPath("hdl", "sound", "*.hex"),
		common.FrameworkPath("bin", "font0.hex"),
		common.FrameworkPath("hdl", "video", "logo*.hex"),
		filepath.Join(os.Getenv("MODULES"), "jt6295", "hdl", "jt6295_up4*.hex"),
		common.CorePath(core, "hdl", "*.hex"),
		common.CorePath(core, "hdl", "*.vh"),
		common.CorePath(core, "hdl", "*.inc"),
		"*.hex",
	} {
		extra, err := filepath.Glob(pattern)
		if err != nil {
			return err
		}
		files = merge(files, extra)
	}
	files = append(files, common.FrameworkPath("hdl", "inc", "jtframe_game_instance.v"))
	if macros.IsSet("JTFRAME_MEMGEN") {
		files = append(files, "mem_ports.inc")
	}
	for _, src := range files {
		if filepath.Base(src) == "fx68k.sv" {
			for _, rom := range []string{"microrom.mem", "nanorom.mem"} {
				files = append(files, filepath.Join(filepath.Dir(src), rom))
			}
			break
		}
	}
	for _, src := range files {
		data, err := os.ReadFile(src)
		if err != nil {
			return err
		}
		name := filepath.Base(src)
		// The shared game instance is an include, never a compilation unit.
		if name == "jtframe_game_instance.v" {
			name += "h"
		} else {
			switch filepath.Ext(name) {
			case ".v", ".sv":
				name = strings.TrimSuffix(name, filepath.Ext(name)) + ".sv"
				data = append([]byte("`include \"jtframe_defs.svh\"\n"), data...)
			case ".vhd", ".vhdl", ".inc", ".vh", ".svh", ".hex", ".mem", ".dat", ".xdc":
			default:
				return fmt.Errorf("unsupported Game Bub source %s", src)
			}
		}
		dest := filepath.Join(rtl, name)
		if common.FileExists(dest) {
			return fmt.Errorf("duplicate Game Bub source %s", name)
		}
		if err = os.WriteFile(dest, data, 0644); err != nil {
			return err
		}
	}
	old, err := os.Lstat("rtl")
	if os.IsNotExist(err) {
		return os.Rename(rtl, "rtl")
	}
	if err != nil {
		return err
	}
	if !old.IsDir() || !common.FileExists("rtl/jtframe_defs.svh") {
		return fmt.Errorf("refusing to replace unmanaged rtl directory")
	}
	previous := filepath.Join(work, "previous")
	if err = os.Rename("rtl", previous); err != nil {
		return err
	}
	if err = os.Rename(rtl, "rtl"); err != nil {
		if restore := os.Rename(previous, "rtl"); restore != nil {
			return fmt.Errorf("%w (restoring generated RTL: %v)", err, restore)
		}
		return err
	}
	return nil
}
