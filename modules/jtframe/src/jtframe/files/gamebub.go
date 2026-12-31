// SPDX-License-Identifier: GPL-3.0-or-later

package files

import (
	"bytes"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"text/template"

	"github.com/Masterminds/sprig/v3"

	"jotego/jtframe/cfgstr"
	"jotego/jtframe/common"
	"jotego/jtframe/macros"
	"jotego/jtframe/mra"
)

var gamebubInclude = regexp.MustCompile("(?m)^[ \t]*`include[ \t]*\"[^\"\r\n]+\"")

// Collect local headers alongside their source, including nested includes.
// Mill would compile included .v and .sv files separately without the h suffix.
func gamebubIncludes(data []byte, src string) ([]byte, []string) {
	var headers []string
	data = gamebubInclude.ReplaceAllFunc(data, func(line []byte) []byte {
		i := bytes.IndexByte(line, '"') + 1
		header := string(line[i : len(line)-1])
		path := filepath.Join(filepath.Dir(src), header)
		if filepath.IsAbs(header) || !common.FileExists(path) {
			return line
		}
		headers = append(headers, path)
		if ext := filepath.Ext(path); ext == ".v" || ext == ".sv" {
			return fmt.Appendf(nil, "%sh\"", line[:len(line)-1])
		}
		return line
	})
	return data, headers
}

// Mill scans rtl/ recursively. Build a fresh tree so sources disabled by a
// macro or removed from files.yaml cannot leak into subsequent builds.
func dumpGamebub(core string, files []string) error {
	color, _ := strconv.Atoi(macros.Get("JTFRAME_COLORW"))
	if color < 4 || color > 8 {
		return fmt.Errorf("Game Bub Rev 4 requires 4 to 8 bits per color")
	}
	for _, key := range []string{"JTFRAME_WIDTH", "JTFRAME_HEIGHT", "JTFRAME_RATE"} {
		if macros.Get(key) == "" {
			return fmt.Errorf("Game Bub video requires %s", key)
		}
	}
	if macros.IsSet("GAMEBUB_WIDE") && macros.Get("JTFRAME_WIDTH") != "416" {
		return fmt.Errorf("Game Bub wide scanout requires a 416-pixel source")
	}
	if macros.IsSet("JTFRAME_LF_BUFFER") {
		if macros.IsSet("JTFRAME_LF_ZOOM") || macros.Get("JTFRAME_LF_HW") != "9" || macros.Get("JTFRAME_LF_VW") != "8" {
			return fmt.Errorf("Game Bub line framebuffer requires 512x256 pages without zoom")
		}
		// jtframe_pxlcen must leave enough clocks for both SRAM transfers.
		pxl := macros.Get("JTFRAME_PXLCLK")
		if pxl != "6" && !(pxl == "8" && macros.IsSet("JTFRAME_SDRAM96")) {
			return fmt.Errorf("Game Bub line framebuffer requires JTFRAME_PXLCLK=6 or JTFRAME_PXLCLK=8 with JTFRAME_SDRAM96")
		}
	}
	if macros.IsSet("JTFRAME_SDRAM_LARGE") && macros.IsSet("JTFRAME_SDRAM_CACHE") {
		return fmt.Errorf("Game Bub dual-chip SDRAM requires the bank controller")
	}
	for _, key := range []string{
		"JTFRAME_SDRAM_XL",
		"JTFRAME_MR_GAME_DDR", "JTFRAME_SRAM",
		"JTFRAME_SAVEGAME", "JTFRAME_CHEAT", "JTFRAME_GAME_UART",
		"JTFRAME_PADDLE", "JTFRAME_SPINNER",
	} {
		if macros.IsSet(key) {
			return fmt.Errorf("Game Bub Rev 4 does not yet support %s", key)
		}
	}
	if err := writeGamebubMetadata(core); err != nil {
		return err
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
		"*.hex", "*.uc", "*.vh",
	} {
		extra, err := filepath.Glob(pattern)
		if err != nil {
			return err
		}
		files = merge(files, extra)
	}
	if macros.IsSet("JTFRAME_MEMGEN") {
		files = append(files, "mem_ports.inc")
	}
	for _, src := range files {
		switch filepath.Base(src) {
		case "fx68k.sv":
			for _, rom := range []string{"microrom.mem", "nanorom.mem"} {
				files = append(files, filepath.Join(filepath.Dir(src), rom))
			}
		case "jt539_regram.sv":
			files = append(files, filepath.Join(filepath.Dir(src), "regseq.hex"))
		}
	}
	// Headers follow the compilation units. The loop also visits local
	// includes discovered while staging each file.
	firstHeader := len(files)
	files = append(files, common.FrameworkPath("hdl", "inc", "jtframe_game_instance.v"))
	cwd, err := os.Getwd()
	if err != nil {
		return err
	}
	seen := make(map[string]string)
	for i := 0; i < len(files); i++ {
		src, err := filepath.Abs(files[i])
		if err != nil {
			return err
		}
		if filepath.Ext(src) == ".sdc" {
			src = strings.TrimSuffix(src, ".sdc") + ".xdc"
		}
		// Keep generated files relative to the build directory and all
		// repository sources relative to JTROOT.
		name, err := filepath.Rel(cwd, src)
		if err != nil || !filepath.IsLocal(name) || filepath.Ext(src) == ".xdc" {
			name, err = filepath.Rel(os.Getenv("JTROOT"), src)
			if err != nil || !filepath.IsLocal(name) {
				return fmt.Errorf("Game Bub: source outside JTROOT: %s", src)
			}
		}
		ext := filepath.Ext(name)
		unit := (ext == ".v" || ext == ".sv") && i < firstHeader
		switch ext {
		case ".v", ".sv":
			if unit {
				name = strings.TrimSuffix(name, ext) + ".sv"
			} else {
				name += "h"
			}
		case ".uc":
			name = strings.TrimSuffix(name, ".uc") + ".mem"
		case ".hex", ".mem", ".dat":
			// $readmem uses the filename relative to the run directory.
			name = filepath.Base(name)
		case ".vh", ".svh", ".inc", ".vhd", ".vhdl", ".xdc":
		default:
			return fmt.Errorf("unsupported Game Bub source %s", src)
		}
		dest := filepath.Join(rtl, name)
		if seen[dest] == src {
			continue
		}
		seen[dest] = src
		data, err := os.ReadFile(src)
		if err != nil {
			return err
		}
		switch ext {
		case ".v", ".sv", ".vh", ".svh", ".inc":
			var headers []string
			data, headers = gamebubIncludes(data, src)
			files = append(files, headers...)
			if unit {
				data = append([]byte("`include \"jtframe_defs.svh\"\n"), data...)
			}
			data = bytes.ReplaceAll(data, []byte(`.uc"`), []byte(`.mem"`))
		}
		if err := os.MkdirAll(filepath.Dir(dest), 0755); err != nil {
			return err
		}
		if common.FileExists(dest) {
			// FIR coefficients can be generated locally and supplied by JTFRAME.
			if filepath.Ext(name) == ".hex" {
				if existing, err := os.ReadFile(dest); err == nil && bytes.Equal(existing, data) {
					continue
				}
			}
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

// A single core package accepts all of its MRA sets. Game Bub resolves
// each accompanying .dip and .RAM from the ROM selected at load time.
func writeGamebubMetadata(core string) error {
	meta, err := mra.ReadCoreROMInfo(core)
	if err != nil {
		return fmt.Errorf("Game Bub: %w", err)
	}
	romMiB, ramBase := 32, 0x12000000
	if macros.IsSet("JTFRAME_SDRAM_LARGE") {
		romMiB, ramBase = 64, 0x16000000
	}
	if meta.ROMSize <= 0 || meta.ROMSize > romMiB<<20 {
		return fmt.Errorf("Game Bub: %s ROM size %#x must fit in the %d MiB ROM window", core, meta.ROMSize, romMiB)
	}
	if meta.NVRAMSize%4 != 0 || meta.NVRAMSize > 32<<20 {
		return fmt.Errorf("invalid default NVRAM size for %s", core)
	}
	if meta.NVRAMSize != 0 {
		macros.Set("GAMEBUB_NVRAM", "1")
	}
	useDIPFile := !macros.IsSet("GAMEBUB_DIP")
	if useDIPFile {
		// If there is no .dip, unconnected switch inputs read high.
		dips := meta.DIPDefaults
		if len(dips) > 8 {
			return fmt.Errorf("DIP defaults for %s exceed 32 bits", core)
		}
		dips = strings.Repeat("f", 8-len(dips)) + dips
		if _, err := strconv.ParseUint(dips, 16, 32); err != nil {
			return fmt.Errorf("invalid DIP defaults for %s: %w", core, err)
		}
		macros.Set("GAMEBUB_DIP", "0x"+dips)
	}
	if err := os.MkdirAll("metadata", 0755); err != nil {
		return err
	}
	title, _, _ := strings.Cut(meta.Name, " (")
	if title == "" {
		title = macros.Get("CORENAME")
	}
	data := struct {
		mra.CoreROMInfo
		Core, Title string
		RAMBase     int
		UseDIPFile  bool
		NativeHDMI  bool
	}{meta, macros.Get("CORENAME"), title, ramBase, useDIPFile, macros.IsSet("GAMEBUB_HDMI_NATIVE")}
	for _, name := range []string{"core.json", "files.json", "settings.json"} {
		path := common.FrameworkPath("target", "gamebub", "metadata", name+".in")
		t, err := template.New(name + ".in").Funcs(sprig.FuncMap()).ParseFiles(path)
		if err != nil {
			return err
		}
		var out bytes.Buffer
		if err := t.Execute(&out, data); err != nil {
			return err
		}
		if err := os.WriteFile(filepath.Join("metadata", name), out.Bytes(), 0644); err != nil {
			return err
		}
	}
	return nil
}
