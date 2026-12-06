/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mem

import (
	"fmt"
	"math"
	"os"
	"strconv"
	"strings"

	"jotego/jtframe/macros"
)

func make_clocks(cfg *MemConfig) {
	for base_clk, cen_entries := range cfg.Clocks {
		for k, cen_cfg := range cen_entries {
			cen_cfg.parse_settings(base_clk)
			cen_entries[k] = cen_cfg
		}
	}
}

func (cen_cfg *ClockCfg) parse_settings(base_clk string) {
	if e := cen_cfg.parse_freq(); e != nil {
		fmt.Printf("Error: %s for clock %s in mem.yaml\n", e.Error(), base_clk)
		os.Exit(1)
	}
	cen_cfg.set_name(base_clk)
	cen_cfg.set_output_string()

	cen_cfg.W = len(cen_cfg.Outputs)
	if cen_cfg.W == 0 {
		fmt.Printf("Error: no outputs specified for clock enable in mem.yaml")
		os.Exit(1)
	}
	cen_cfg.set_gate_signal()
	// Either the mul/div pair or the frequency may be specified
	if e := cen_cfg.set_factors(); e != nil {
		fmt.Println(e)
		os.Exit(1)
	}
}

func (cen_cfg *ClockCfg) set_name(base_clk string) {
	mode96 := macros.IsSet("JTFRAME_SDRAM96")

	cen_cfg.ClkName = base_clk
	cen_cfg.ratio = 1.0
	if mode96 { // clk is 96MHz
		switch base_clk {
		case "clk24":
			cen_cfg.ratio = 0.25
		case "clk48":
			cen_cfg.ratio = 0.5
		case "clk96":
			cen_cfg.ratio = 1.0
		}
		if cen_cfg.ClkName == "clk96" {
			cen_cfg.ClkName = "clk"
		}
	} else { // clk is 48MHz
		switch base_clk {
		case "clk24":
			cen_cfg.ratio = 0.5
		case "clk48":
			cen_cfg.ratio = 1.0
		case "clk96":
			cen_cfg.ratio = 2.0
		}
		if cen_cfg.ClkName == "clk48" && !mode96 {
			cen_cfg.ClkName = "clk"
		}
	}
}

func (cen_cfg *ClockCfg) set_output_string() {
	cen_cfg.OutStr = ""
	first := true
	for j, s := range cen_cfg.Outputs {
		if !first {
			cen_cfg.OutStr = ", " + cen_cfg.OutStr
		}
		if strings.Index(s, "cen") == -1 {
			cen_cfg.Outputs[j] += "_cen"
			s = cen_cfg.Outputs[j]
		}
		cen_cfg.OutStr = s + cen_cfg.OutStr
		first = false
	}
}

func (cen_cfg *ClockCfg) set_gate_signal() {
	if len(cen_cfg.Gate) == 0 {
		cen_cfg.Busy = "1'b0"
	} else {
		aux := make([]string, len(cen_cfg.Gate))
		for k, each := range cen_cfg.Gate {
			aux[k] = fmt.Sprintf("(%s_cs & ~%s_ok)", each, each)
		}
		cen_cfg.Busy = strings.Join(aux, " | ")
	}
}

func (cen_cfg *ClockCfg) set_factors() error {
	fmhz := macros.GetInt("JTFRAME_MCLK")
	cen_cfg.KHz = int(float64(fmhz) * cen_cfg.ratio / 1000)
	if e := cen_cfg.find_factors(float64(fmhz) * cen_cfg.ratio); e != nil {
		return fmt.Errorf("Error: %w", e)
	}
	if cen_cfg.Div == 0 || cen_cfg.Mul == 0 {
		return fmt.Errorf("Cannot build clock enable signal %s", cen_cfg.OutStr)
	}
	cen_cfg.WC = int(math.Ceil(math.Log2(float64(max(cen_cfg.Div, cen_cfg.Mul))))) + 1
	cen_cfg.Comment = fmt.Sprintf("%d = %d*%d/%d", int(int(float64(fmhz)*cen_cfg.ratio)*cen_cfg.Mul/cen_cfg.Div), int(float64(fmhz)*cen_cfg.ratio), cen_cfg.Mul, cen_cfg.Div)
	return nil
}

func (cen_cfg *ClockCfg) find_factors(fin float64) error {
	if cen_cfg.freq != 0 && cen_cfg.Mul > 1 {
		return fmt.Errorf("freq and mul cannot be specified together for clock %s unless mul is 1", cen_cfg.ClkName)
	}
	if cen_cfg.Div == 0 || cen_cfg.Mul == 0 {
		if cen_cfg.freq == 0 {
			return fmt.Errorf("neither the frequency nor the mul/div values were defined for clock %s", cen_cfg.ClkName)
		}
		if cen_cfg.Mul == 1 {
			cen_cfg.Div = find_div_for_mul(fin, cen_cfg.freq, cen_cfg.Mul)
		} else {
			cen_cfg.Mul, cen_cfg.Div = find_div(fin, cen_cfg.freq)
		}
	}
	return nil
}

func (cen_cfg *ClockCfg) parse_freq() error {
	s := strings.TrimSpace(cen_cfg.Freq)
	cen_cfg.freq = 0
	if s == "" {
		return nil
	}
	if before, ok := strings.CutSuffix(s, "Hz"); ok {
		s = strings.TrimSpace(before)
		if s == "" {
			return fmt.Errorf("empty frequency value")
		}
	}
	s = strings.TrimSpace(s)
	mul := 1.0
	last := s[len(s)-1]
	switch last {
	case 'p':
		mul = 1e-12
	case 'n':
		mul = 1e-9
	case 'u':
		mul = 1e-6
	case 'm':
		mul = 1e-3
	case 'k':
		mul = 1e3
	case 'M':
		mul = 1e6
	case 'G':
		mul = 1e9
	case 'T':
		mul = 1e12
	}
	if mul != 1.0 {
		s = strings.TrimSpace(s[:len(s)-1])
		if s == "" {
			return fmt.Errorf("invalid frequency %q", cen_cfg.Freq)
		}
	}
	s = strings.TrimSpace(s)
	v, e := strconv.ParseFloat(s, 64)
	if e != nil {
		return fmt.Errorf("cannot parse frequency %q", cen_cfg.Freq)
	}
	cen_cfg.freq = v * mul
	if cen_cfg.freq < 1.0 {
		return fmt.Errorf("frequency %q must be >= 1.0 Hz", cen_cfg.Freq)
	}
	return nil
}

func find_div_for_mul(fin, fout float64, mul int) int {
	_, d := best_fraction(fin, fout, func(float64) float64 { return float64(mul) })
	return d
}

func find_div(fin, fout float64) (int, int) {
	ratio := fout / fin
	return best_fraction(fin, fout, func(d float64) float64 { return math.Round(ratio * d) })
}

// best_fraction finds the divider d, up to 64k, that brings fin*n/d
// closest to fout, where n depends on d
func best_fraction(fin, fout float64, numerator func(float64) float64) (int, int) {
	best_n, best_d := 0.0, 0.0
	best := fin
	for d := 1.0; d < 1024*64; d++ {
		n := numerator(d)
		f := fin * n / d
		err := math.Abs(fout - f)
		if err < best {
			best_n = n
			best_d = d
			best = err
		}
	}
	return int(best_n), int(best_d)
}
