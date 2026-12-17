/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-7-2022 */

package cfgstr

import (
	//"text/template"
	"bytes"
	"fmt"
	"io"
	"log"
	"maps"
	"os"
	"slices"
	"strconv"
	"strings"
	"text/template"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
)

func (cfg *Config) Run() (e error) {
	def, e := cfg.prepare_macros()
	if e != nil {
		return e
	}
	return cfg.dump_macros(def)
}

func (cfg Config) prepare_macros() (map[string]string, error) {
	e := macros.MakeMacrosWithout(cfg.Core, cfg.Target, cfg.Discard, cfg.Add...)
	return macros.CopyToMap(), e
}

func (cfg Config) dump_macros(def map[string]string) error {
	switch cfg.Output {
	case "cfgstr":
		{
			cfgstr, e := cfg.make_cfgstr(def)
			if e != nil {
				return e
			}
			dump_cfgstr(cfgstr)
			// show the config string
			if cfg.Verbose {
				fmt.Printf("def.Config for target %s (%d bits)\n\n", cfg.Target, len(cfgstr)*8)
				fmt.Println(cfgstr, "\n\nBreak up:")
				aux := strings.SplitSeq(cfgstr, ";")
				for s := range aux {
					fmt.Println("\t", s)
				}
			}
		}
	case "cpp":
		dump_cpp(def)
	case "bash":
		dump_bash(def)
	case "quartus":
		dump_verilog(def, "set_global_assignment -name VERILOG_MACRO \"%s=%s\"", false)
	case "iverilog", "verilator":
		dump_verilog(def, "+define+%s=%s", false) // do not escape quotes
	case "ncverilog", "synapticad", "modelsim", "questasim":
		dump_verilog(def, "+define+%s=%s", true) // escape quotes
	case "xcelium":
		dump_verilog(def, "-define %s=%s", true) // escape quotes
	default:
		{
			return fmt.Errorf("cfgstr: requested invalid output '%s'\n", cfg.Output)
		}
	}
	return nil
}

func (cfg Config) make_cfgstr(def map[string]string) (cfgstr string, e error) {
	var tpath string
	if cfg.Template == "" {
		tfolder := cfg.Target
		if cfg.Target == "sidi" || cfg.Target == "sidi128" { // SiDi shares the config string with MiST
			tfolder = "mist"
		}
		if cfg.Target == "pocket" || cfg.Target == "gamebub" { // These targets have no config string
			return "", nil
		}
		tpath = common.FrameworkPath("target", tfolder, "cfgstr")
	} else {
		tpath = cfg.Template
	}
	t, e := template.ParseFiles(tpath)
	if e != nil {
		return "", e
	}
	var buffer bytes.Buffer
	if e = t.Execute(&buffer, def); e != nil {
		return "", e
	}
	cfgstr = buffer.String()
	// Trim spaces
	chunks := strings.Split(cfgstr, ";")
	cfgstr = ""
	for _, s := range chunks {
		cfgstr = cfgstr + strings.TrimSpace(s) + ";"
	}
	// Removes any ; at the end
	for len(cfgstr) > 0 && cfgstr[len(cfgstr)-1] == ';' {
		cfgstr = cfgstr[0 : len(cfgstr)-1]
	}
	return cfgstr, nil
}

func dump_cfgstr(cfgstr string) {
	f, err := os.Create("cfgstr.hex")
	if err != nil {
		log.Fatal(err)
	}
	defer f.Close()
	for k, c := range cfgstr {
		fmt.Fprintf(f, "%02X ", c)
		if k&0xf == 0xf {
			fmt.Fprintln(f, "")
		}
	}
	for k := len(cfgstr); k < 1024; k++ {
		fmt.Fprintf(f, "00 ")
		if k&0xf == 0xf {
			fmt.Fprintln(f, "")
		}
	}
}

func dump_bash(def map[string]string) {
	for k, v := range def {
		fmt.Printf("export %s=\"%s\"\n", k, v)
	}
}

func dump_cpp(def map[string]string) {
	expected := map[string]bool{
		"JTFRAME_CLK24":   false,
		"JTFRAME_CLK48":   false,
		"JTFRAME_SDRAM96": false,
	}
	for k, v := range def {
		if k == "JTFRAME_PLL" {
			if khz, e := macros.PLLkHz(v); e == nil {
				v = strconv.Itoa(khz)
			}
		}
		if k == "JTFRAME_MCLK" && (v == "48000000" || v == "96000000") {
			continue
		}
		if k == "JTFRAME_PROM_START" {
			if value, err := macros.Eval(v); err == nil {
				v = fmt.Sprintf("%d", value)
			}
		}
		// Get only the numerical part
		fmt.Printf("#define _%s %s\n", k, v)
		_, exists := expected[k]
		if exists {
			expected[k] = true
		}
	}
	for k, v := range expected {
		fmt.Printf("const bool %s = %t;\n", k, v)
	}
}

func dump_verilog(def map[string]string, fmtstr string, esc_quotes bool) {
	writeVerilog(os.Stdout, def, fmtstr, esc_quotes)
}

// VerilogHeader uses the same width and number conversions as the tool flags.
func VerilogHeader() []byte {
	var header bytes.Buffer
	header.WriteString("`ifndef JTFRAME_DEFS_SVH\n`define JTFRAME_DEFS_SVH\n")
	writeVerilog(&header, macros.CopyToMap(), "`define %s %s", false)
	header.WriteString("`endif\n")
	return header.Bytes()
}

func writeVerilog(w io.Writer, def map[string]string, fmtstr string, esc_quotes bool) {
	pllsim := "10.416"
	for _, k := range slices.Sorted(maps.Keys(def)) {
		v := def[k]
		// Optionally escape quote characters
		apost := "'"
		if esc_quotes {
			v = strings.ReplaceAll(v, "\"", "\\\"")
			apost = "\\'"
		}
		if len(v) > 2 && v[0:2] == "0x" {
			val, _ := strconv.ParseInt(v, 0, 0)
			v = fmt.Sprintf("'h%X", val)
		}
		// Output the key=value pair in the format
		// given by fmtstr, but skip it if the value
		// contains spaces, as simulators will get
		// confused
		if strings.Index(v, " ") == -1 {
			if k == "JTFRAME_WIDTH" || k == "JTFRAME_HEIGHT" {
				vint, e := strconv.Atoi(v)
				if e != nil {
					fmt.Printf("Error in %s definition (%s) when converting to integer: ", k, v)
					fmt.Println(e)
					os.Exit(1)
				}
				if macros.IsSet("NCVERILOG") {
					apost = "'"
				}
				if vint < 512 {
					v = "9" + apost + "d" + v
				} else {
					v = "10" + apost + "d" + v
				}
			}
			fmt.Fprintf(w, fmtstr+"\n", k, v)
		}
		if k == "JTFRAME_PLL" {
			// Converts to ns for simulation
			khz, err := macros.PLLkHz(v)
			if err != nil {
				log.Fatal("cfgstr: while parsing JTFRAME_PLL ", nil)
			}
			ns := 1e6 / float32(khz*16)
			pllsim = fmt.Sprintf("%.3f", ns)
		}
	}
	// Output an extra macro used by fast_pll.v
	fmt.Fprintf(w, fmtstr+"\n", "JTFRAME_PLLSIM", pllsim)
}
