// SPDX-License-Identifier: GPL-3.0-or-later

package files

import (
	"bytes"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
)

func TestVLM5030Sources(t *testing.T) {
	t.Cleanup(macros.Backup())
	for _, tc := range []struct {
		target  string
		extra   string
		verilog bool
	}{
		{"mister", "", false},
		{"mist", "", false},
		{"mister", "VERILATOR", true},
		{"gamebub", "", true},
	} {
		t.Run(tc.target+tc.extra, func(t *testing.T) {
			fl := file_list{args: Args{Corename: "yiear", Target: tc.target, AddMacro: tc.extra}}
			if err := fl.prepare_macros(); err != nil {
				t.Fatal(err)
			}
			files, err := fl.parse_yaml_file(filepath.Join(os.Getenv("MODULES"), "vlm5030", "cfg", "files.yaml"))
			if err != nil {
				t.Fatal(err)
			}
			want := []string{"vlm5030_gl.vhd", "vlm5030_pack.vhd", "vlm5030_subcircuits.vhd", "clock_functions_pack.vhd"}
			if tc.verilog {
				want = []string{"vlm5030.v"}
			}
			if !slices.Equal(basenames(files), want) {
				t.Fatalf("got %v, want %v", files, want)
			}
		})
	}
}

func TestGamebubTiming(t *testing.T) {
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	t.Chdir(t.TempDir())
	fl := file_list{args: Args{Corename: "gng", Target: "gamebub", Format: "syn"}}
	if err := fl.prepare_macros(); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile("mem_ports.inc", nil, 0644); err != nil {
		t.Fatal(err)
	}
	// System 16B alone selects three different timing.sdc files.
	root := os.Getenv("JTROOT")
	paths := []string{
		"cores/cps3/syn/timing",
		"cores/s16/syn/timing", "cores/s16b/syn/timing",
		"modules/jt8051/syn/timing", "modules/jtframe/syn/cpu/ika32010/timing",
		"modules/jttc0030cmd/syn/timing", "modules/jtz8000/syn/timing",
	}
	var sources []string
	for _, path := range paths {
		sources = append(sources, filepath.Join(root, path+".sdc"))
	}
	if err := fl.dump_files(sources); err != nil {
		t.Fatal(err)
	}
	for _, path := range paths {
		want, err := os.ReadFile(filepath.Join(root, path+".xdc"))
		if err != nil {
			t.Fatal(err)
		}
		got, err := os.ReadFile(filepath.Join("rtl", path+".xdc"))
		if err != nil || len(got) == 0 || !bytes.Equal(got, want) {
			t.Fatalf("incorrect Vivado constraints for %s: %v", path, err)
		}
	}
	if err := fl.dump_files([]string{filepath.Join(root, "unmapped.sdc")}); err == nil || !strings.Contains(err.Error(), "unmapped.xdc") {
		t.Fatal("silently dropped a timing dependency")
	}
	if err := fl.dump_files([]string{filepath.Join(root, "..", "outside.sdc")}); err == nil || !strings.Contains(err.Error(), "outside JTROOT") {
		t.Fatal("accepted a timing file outside JTROOT")
	}
}

func TestGamebubS16Sources(t *testing.T) {
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	t.Chdir(t.TempDir())
	fl := file_list{args: Args{Corename: "s16", Target: "gamebub", Format: "syn"}}
	if err := fl.prepare_macros(); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile("mem_ports.inc", nil, 0644); err != nil {
		t.Fatal(err)
	}
	var files []string
	for _, cfg := range []string{"cpu/t48.yaml", "files.yaml"} {
		sources, err := fl.parse_yaml_file(common.FrameworkPath("cfg", cfg))
		if err != nil {
			t.Fatal(err)
		}
		files = merge(files, sources)
	}
	if err := fl.dump_files(files); err != nil {
		t.Fatal(err)
	}
	for _, cpu := range []string{"t48", "pauloblaze"} {
		for _, file := range []string{"alu.vhd", "decoder.vhd"} {
			path := filepath.Join("modules/jtframe/hdl/cpu", cpu, file)
			want, err := os.ReadFile(filepath.Join(os.Getenv("JTROOT"), path))
			if err != nil {
				t.Fatal(err)
			}
			got, err := os.ReadFile(filepath.Join("rtl", path))
			if err != nil || !bytes.Equal(got, want) {
				t.Fatalf("incorrect source for %s: %v", path, err)
			}
		}
	}
}

func TestGamebubLocalIncludes(t *testing.T) {
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	t.Chdir(t.TempDir())
	fl := file_list{args: Args{Corename: "gng", Target: "gamebub", Format: "syn"}}
	if err := fl.prepare_macros(); err != nil {
		t.Fatal(err)
	}
	if err := os.Mkdir("cpu", 0755); err != nil {
		t.Fatal(err)
	}
	const source = "module cpu;\n  `include \"cpu.inc\" // local\n  `include \"mem_ports.inc\"\nendmodule\n"
	for name, content := range map[string]string{
		"mem_ports.inc":  "wire [WIDTH-1:0] data;\n",
		"cpu/cpu.v":      source,
		"cpu/cpu.inc":    "`include \"opcodes.sv\"\n",
		"cpu/opcodes.sv": "localparam WIDTH = `JTFRAME_WIDTH;\n",
	} {
		if err := os.WriteFile(name, []byte(content), 0644); err != nil {
			t.Fatal(err)
		}
	}
	if err := fl.dump_files([]string{"cpu/cpu.v"}); err != nil {
		t.Fatal(err)
	}
	if err := os.Rename("cpu", "original"); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile("rtl/cpu/cpu.sv")
	if err != nil || string(data) != "`include \"jtframe_defs.svh\"\n"+source {
		t.Fatalf("unexpected staged source %q (%v)", data, err)
	}
	if _, err := os.Stat("rtl/cpu/opcodes.svh"); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat("rtl/cpu/opcodes.sv"); !os.IsNotExist(err) {
		t.Fatal("included opcodes should not be compiled separately")
	}
	if _, err := exec.LookPath("iverilog"); err == nil {
		cmd := exec.Command("iverilog", "-g2012", "-grelative-include", "-I.", "-tnull", "cpu/cpu.sv")
		cmd.Dir = "rtl"
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("iverilog: %v\n%s", err, out)
		}
	}
}

func TestGamebubFramebuffer(t *testing.T) {
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	sram := common.FrameworkPath("target", "gamebub", "hdl", "jtframe_gamebub_fb.sv")
	for _, tc := range []struct {
		name, flags string
		external    bool
	}{
		{"bram", "", false},
		{"sram", "GAMEBUB_FB_SRAM", true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			fl := file_list{args: Args{Corename: "gng", Target: "gamebub", Format: "syn", AddMacro: tc.flags}}
			if err := fl.prepare_macros(); err != nil {
				t.Fatal(err)
			}
			files, err := fl.collect_target()
			if err != nil {
				t.Fatal(err)
			}
			if slices.Contains(files, sram) != tc.external {
				t.Errorf("expected SRAM controller enabled = %t", tc.external)
			}
			if slices.Contains(basenames(files), "sram_fb.xdc") != tc.external || slices.Contains(basenames(files), "sram_lf.xdc") {
				t.Errorf("unexpected SRAM constraints for %s", tc.name)
			}
		})
	}
}

func TestGamebubBankController(t *testing.T) {
	t.Cleanup(macros.Backup())
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	const mirror = "jtframe_gamebub_sdram_mirror"
	const interleave = "jtframe_gamebub_sdram_interleave"
	for _, tc := range []struct {
		core, target, flags, want string
	}{
		{"gng", "gamebub", "", mirror},
		{"outrun", "gamebub", "", mirror},
		{"rungun", "gamebub", "", mirror},
		{"cps2", "gamebub", "", interleave},
		{"gng", "gamebub", "GAMEBUB_SDRAM_INTERLEAVE", interleave},
		{"gng", "gamebub", "JTFRAME_SDRAM_CACHE", ""},
		{"gng", "mister", "", ""},
	} {
		t.Run(tc.core+"/"+tc.target+tc.flags, func(t *testing.T) {
			fl := file_list{args: Args{Corename: tc.core, Target: tc.target, Format: "syn", AddMacro: tc.flags}}
			if err := fl.prepare_macros(); err != nil {
				t.Fatal(err)
			}
			files, err := fl.collect_target()
			if err != nil {
				t.Fatal(err)
			}
			if got := macros.Get("JTFRAME_SDRAM_CONTROLLER"); got != tc.want {
				t.Fatalf("controller %q, want %q", got, tc.want)
			}
			for _, name := range []string{mirror, interleave} {
				if slices.Contains(basenames(files), name+".sv") != (tc.want == name) {
					t.Fatalf("incorrect source selection for %s", name)
				}
			}
		})
	}
}

func TestGamebubDualChipRequiresBankController(t *testing.T) {
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	t.Chdir(t.TempDir())
	fl := file_list{args: Args{Corename: "cps2", Target: "gamebub", Format: "syn", AddMacro: "JTFRAME_SDRAM_CACHE"}}
	if err := fl.prepare_macros(); err != nil {
		t.Fatal(err)
	}
	if err := fl.dump_files(nil); err == nil || !strings.Contains(err.Error(), "bank controller") {
		t.Fatalf("expected rejection of dual-chip burst mode, got %v", err)
	}
}

func TestGamebubLineBuffer(t *testing.T) {
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	for _, tc := range []struct {
		core, flags, wantErr string
	}{
		{"gals", "", ""},
		{"outrun", "", ""},
		{"outrun", "JTFRAME_SDRAM96", ""},
		{"rungun", "", ""},
		{"gals", "JTFRAME_PXLCLK=8", "JTFRAME_PXLCLK"},
		{"gals", "JTFRAME_LF_HW=10", "512x256"},
		{"gals", "JTFRAME_LF_ZOOM", "zoom"},
	} {
		t.Run(tc.core+"/"+tc.flags, func(t *testing.T) {
			t.Chdir(t.TempDir())
			fl := file_list{args: Args{Corename: tc.core, Target: "gamebub", Format: "syn", AddMacro: tc.flags}}
			if err := fl.prepare_macros(); err != nil {
				t.Fatal(err)
			}
			files, err := fl.collect_target()
			if err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile("mem_ports.inc", nil, 0644); err != nil {
				t.Fatal(err)
			}
			err = fl.dump_files(files)
			if tc.wantErr != "" {
				if err == nil || !strings.Contains(err.Error(), tc.wantErr) {
					t.Fatalf("want error containing %q, got %v", tc.wantErr, err)
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			for _, name := range []string{
				"target/gamebub/hdl/jtframe_gamebub_lf.sv",
				"target/gamebub/syn/sram_lf.xdc",
				"hdl/video/jtframe_lfbuf_line.sv",
			} {
				if _, err := os.Stat(filepath.Join("rtl/modules/jtframe", name)); err != nil {
					t.Fatal(err)
				}
			}
		})
	}
}

func TestGamebubPLLs(t *testing.T) {
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	target := common.FrameworkPath("target", "gamebub")
	for _, family := range []string{"5000", "6000", "6048", "6125", "6144", "6293", "6443", "6671", "7000", "7159"} {
		for _, mode := range []string{"normal", "fast"} {
			t.Run(family+"/"+mode, func(t *testing.T) {
				fl := file_list{args: Args{Corename: "gng", Target: "gamebub", Format: "syn",
					AddMacro: "JTFRAME_PLL=jtframe_pll" + family}}
				if mode == "fast" {
					fl.args.AddMacro += ",JTFRAME_SDRAM96"
				}
				if err := fl.prepare_macros(); err != nil {
					t.Fatal(err)
				}
				files, err := fl.collect_target()
				if err != nil {
					t.Fatal(err)
				}
				var plls []string
				for _, path := range files {
					if filepath.Base(path) == "pll.sv" {
						plls = append(plls, path)
					}
				}
				want := filepath.Join(target, "hdl", "pll"+family, "pll.sv")
				mmcm := filepath.Join(target, "hdl", "jtframe_gamebub_mmcm.sv")
				if !slices.Equal(plls, []string{want}) || !slices.Contains(files, mmcm) {
					t.Fatalf("want %s and its MMCM, got %v", want, files)
				}
				// Icarus is optional on build hosts. When present, compare the
				// elaborated primitive parameters with the clocks used by Chisel.
				if _, err := exec.LookPath("iverilog"); err != nil {
					return
				}
				sim := filepath.Join(t.TempDir(), "pll")
				args := []string{"-g2012", "-s", "pll_tb", "-o", sim}
				if mode == "fast" {
					args = append(args, "-DJTFRAME_SDRAM96")
				}
				for _, key := range []string{"JTFRAME_MCLK", "GAMEBUB_DISPLAY_HZ", "GAMEBUB_SPI_HZ"} {
					args = append(args, "-D"+key+"="+macros.Get(key))
				}
				args = append(args, want, mmcm, filepath.Join(target, "ver", "host_tb.sv"), filepath.Join(target, "ver", "pll_tb.sv"))
				if out, err := exec.Command("iverilog", args...).CombinedOutput(); err != nil {
					t.Fatalf("iverilog: %v\n%s", err, out)
				}
				if out, err := exec.Command("vvp", sim).CombinedOutput(); err != nil {
					t.Fatalf("vvp: %v\n%s", err, out)
				}
			})
		}
	}
}
