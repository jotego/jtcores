/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-9-2022 */

package mem

import (
	"bytes"
	"fmt"
	"os"
	"path/filepath"
	"text/template"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"

	"github.com/Masterminds/sprig/v3" // more template functions
)

func make_dump2bin(corename string, cfg *MemConfig) (e error) {
	if len(cfg.Ioctl.Buses) == 0 {
		return
	}
	tpath := common.FrameworkPath("src", "jtframe", "mem", "dump2bin.sh")
	t, e := template.New("dump2bin.sh").Funcs(funcMap).Funcs(sprig.FuncMap()).ParseFiles(tpath)
	if e != nil {
		return e
	}
	var buffer bytes.Buffer
	if e = t.Execute(&buffer, cfg); e != nil {
		return e
	}
	// Dump the file
	outpath := common.CorePath(corename, "ver", "game")
	// derivative cores may not have a permanent ver folder
	if e = os.MkdirAll(outpath, 0777); e != nil {
		return e
	}
	outpath = filepath.Join(outpath, "dump2bin.sh")
	e = os.WriteFile(outpath, buffer.Bytes(), 0755)
	if e != nil {
		return e
	}
	if cfg.verbose {
		fmt.Printf("%s created\n", outpath)
	}
	return nil
}

func make_ioctl(cfg *MemConfig) (int, error) {
	found := false
	dump_size := 0
	total_blocks := 0
	tosave := make([]*BRAMBus, len(cfg.BRAM))
	for k, each := range cfg.BRAM {
		if each.Ioctl.Order >= len(tosave) {
			return 0, fmt.Errorf("ioctl.order is too big for element %s in mem.yaml", each.Name)
		}
		if each.Ioctl.Save {
			found = true
			if prev := tosave[each.Ioctl.Order]; prev != nil {
				return 0, fmt.Errorf("mem.yaml: BRAM %s and %s use the same ioctl.order (%d)",
					prev.Name, each.Name, each.Ioctl.Order)
			}
			tosave[each.Ioctl.Order] = &cfg.BRAM[k]
		}
	}
	for _, each := range tosave {
		if each == nil {
			continue
		}
		each.Simfile.Enabled = true
		if each.Ioctl.Order >= len(cfg.Ioctl.Buses) {
			return 0, fmt.Errorf("mem.yaml: too many IOCTL buses for BRAM")
		}
		ioinfo := &cfg.Ioctl.Buses[each.Ioctl.Order] // fill data for ioctl_dump module
		ioinfo.Name = each.Name
		ioinfo.AW = each.Addr_width
		ioinfo.AWl = each.Data_width >> 4
		ioinfo.Amx = each.Name + "_amux"
		ioinfo.A = each.Name + "_addr"
		if each.Addr != "" {
			ioinfo.A = each.Addr
		}
		ioinfo.DW = each.Data_width
		ioinfo.Dout = each.Name + "_dout"
		ioinfo.Din = each.Din
		each.Addr = each.Name + "_amux"
		// restore
		if ioinfo.DW == 8 {
			ioinfo.We = "1'b0"
		} else {
			ioinfo.We = fmt.Sprintf("%d'd0", ioinfo.DW>>3)
		}
		if each.Ioctl.Restore {
			if each.Rw {
				ioinfo.We = each.We
				if each.We == "" {
					ioinfo.We = fmt.Sprintf("%d'd0", each.Data_width>>3)
				}
			}
			each.We = each.Name + "_wemx"
			if each.Data_width == 8 {
				each.We += "[0]"
			}
			each.Din = each.Name + "_dimx"
		}
		// size
		const block_size = 6
		dump_size += 1 << each.Addr_width
		ioinfo.Size = 1 << each.Addr_width
		ioinfo.SizekB = ioinfo.Size >> 10
		ioinfo.Blocks = ioinfo.Size >> block_size
		ioinfo.SkipBlocks = total_blocks
		total_blocks += ioinfo.Blocks
		if (ioinfo.Blocks << block_size) != ioinfo.Size {
			fmt.Printf("WARNING: there is an ioctl request in mem.yaml lower than %d bytes. This will not be restored correctly in dump2bin.sh\n", 1<<block_size)
		}
	}
	cfg.Ioctl.SkipAll = total_blocks
	if found {
		cfg.Ioctl.Dump = true
		cfg.Ioctl.DinName = "ioctl_aux" // block game module output
	} else {
		cfg.Ioctl.DinName = "ioctl_din" // let it come from game module
	}
	// fill in blank ones
	for k, _ := range cfg.Ioctl.Buses {
		each := &cfg.Ioctl.Buses[k]
		if each.DW == 0 {
			each.DW = 8
			each.Dout = "8'd0"
			each.A = "1'b0"
			each.We = "1'b0"
		}
	}
	check_ioctl_size(dump_size, cfg.verbose)
	return dump_size, nil
}

// warn if JTFRAME_IOCTL_RD is below the required one
func check_ioctl_size(dump_size int, verbose bool) {
	if dump_size == 0 {
		return
	}
	ioctl_rd := macros.GetInt("JTFRAME_IOCTL_RD")
	suggest := ioctl_rd < dump_size || verbose
	if ioctl_rd < dump_size {
		suggest = true
		fmt.Printf("WARNING: JTFRAME_IOCTL_RD in macros.def is %d too short.\n", dump_size-ioctl_rd)
	}
	if suggest {
		fmt.Printf("Set:\tJTFRAME_IOCTL_RD=%d to cover for mem.yaml requirements\n", dump_size)
		fmt.Println("\tadd extra space to JTFRAME_IOCTL_RD to cover for data dumped directly from the game module.")
	}
}
