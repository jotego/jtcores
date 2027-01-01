/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-9-2022 */

package mem

import (
	"fmt"
	"os"
	"path/filepath"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
)

func Run(args Args) (e error) {
	cfg := MemConfig{verbose: args.Verbose}
	var extra_macros []string
	if args.Nodbg {
		if cfg.verbose {
			fmt.Println("Defining macro JTFRAME_RELEASE")
		}
		extra_macros = []string{macros.JTFRAME_RELEASE}
	}
	if e = macros.MakeMacrosWithout(args.Core, args.Target, args.Discard, append(extra_macros, args.Add...)...); e != nil {
		return e
	}
	if e = ParseFile(args.Core, "mem.yaml", &cfg); e != nil {
		return e
	}
	if e = bankOffset(&cfg, args.Core); e != nil {
		return e
	}
	if e = cfg.make_region_map(); e != nil {
		return e
	}
	// Checks
	if e = cfg.check_sdram(); e != nil {
		return e
	}
	if e = cfg.check_bram(); e != nil {
		return e
	}
	cfg.calc_prom_we()
	// Data arrangement
	fill_implicit_ports(&cfg)
	if _, e = make_ioctl(&cfg); e != nil {
		return e
	}
	if e = cfg.fill_gfx_sort(); e != nil {
		return e
	}
	// Fill the clock configuration
	if e = make_clocks(&cfg); e != nil {
		return e
	}
	// derivative cores may not have a permanent hdl folder
	if e = args.make_outdir(); e != nil {
		return e
	}
	// Audio configuration
	e = Make_audio(&cfg, args.Core, args.get_path("", false))
	if e != nil {
		return e
	}
	// Execute the template
	cfg.Core = args.Core
	e = make_sdram(args, &cfg)
	if e != nil {
		return e
	}
	e = add_game_ports(args, &cfg)
	if e != nil {
		return e
	}
	e = make_dump2bin(args.Core, &cfg)
	if e != nil {
		return e
	}
	return nil
}

func (arg Args) get_path(fname string, prefix bool) string {
	if prefix {
		fname = "jt" + arg.Core + fname
	}
	if arg.Local {
		return fname
	}
	return filepath.Join(common.CorePath(arg.Core, arg.Target), fname)
}

func (arg Args) make_outdir() error {
	if arg.Local {
		return nil
	}
	return os.MkdirAll(common.CorePath(arg.Core, arg.Target), 0777)
}

func slot_addr_width(bus SDRAMBus) string {
	if bus.Data_width == 8 {
		return fmt.Sprintf("%2d", bus.Addr_width)
	} else {
		return fmt.Sprintf("%2d", bus.Addr_width-1)
	}
}

func ResolveSimfileDataWidth(kind, name string, data_width int, big_endian bool) (int, error) {
	switch data_width {
	case 8, 16, 32, 64, 128:
	default:
		return 0, fmt.Errorf("%s %s uses unsupported data_width %d", kind, name, data_width)
	}

	if !big_endian {
		return data_width, nil
	}
	if data_width == 8 {
		return 0, fmt.Errorf("%s %s cannot use simfile.big_endian with 8-bit data width", kind, name)
	}
	switch data_width {
	case 16, 32:
		return data_width, nil
	default:
		return 0, fmt.Errorf("%s %s uses data_width %d with simfile.big_endian (use 16 or 32 bits)", kind, name, data_width)
	}
}

// ParamSymbols maps each mem.yaml parameter to its value, for
// macros.EvalWith. An empty value stands for the macro of the same name
func ParamSymbols(params []Param) map[string]string {
	symbols := make(map[string]string, len(params))
	for _, each := range params {
		symbols[each.Name] = each.Value
	}
	return symbols
}

func report_bad_int(macro_name string) bool {
	if !macros.IsInt(macro_name) {
		fmt.Printf("Missing or invalid %s\n", macro_name)
		return true
	}
	return false
}
