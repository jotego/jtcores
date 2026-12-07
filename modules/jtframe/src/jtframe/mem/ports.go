/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-9-2022 */

package mem

import (
	"bytes"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"text/template"

	"jotego/jtframe/common"

	"github.com/Masterminds/sprig/v3" // more template functions
)

func make_sdram(finder path_finder, cfg *MemConfig) (e error) {
	tpath := common.FrameworkPath("hdl", "inc")
	game_sdram := filepath.Join(tpath, "game_sdram.v")
	game_audio := filepath.Join(tpath, "game_audio.v")
	ioctl_dump := filepath.Join(tpath, "ioctl_dump.v")
	prom_dwnld := filepath.Join(tpath, "prom_dwnld.v")
	t := template.New("game_sdram.v").Funcs(funcMap).Funcs(sprig.FuncMap())
	t.Funcs(audio_template_functions)
	_, e = t.ParseFiles(game_audio, game_sdram, ioctl_dump, prom_dwnld)
	if e != nil {
		return e
	}
	var buffer bytes.Buffer
	if e = t.Execute(&buffer, cfg); e != nil {
		return e
	}
	// Dump the file
	outpath := finder.get_path("_game_sdram.v", true)
	return os.WriteFile(outpath, buffer.Bytes(), 0644)
}

func add_game_ports(args Args, cfg *MemConfig) (e error) {
	tpath := common.FrameworkPath("hdl", "inc", "ports.v")
	t, e := template.New("ports.v").Funcs(funcMap).Funcs(sprig.FuncMap()).ParseFiles(tpath)
	if e != nil {
		return e
	}
	var buffer bytes.Buffer
	if e = t.Execute(&buffer, cfg); e != nil {
		return e
	}
	return os.WriteFile(args.get_path("mem_ports.inc", false), buffer.Bytes(), 0644)
}

func (cfg *MemConfig) check_bram() error {
	prom_cnt := 0
	for k, _ := range cfg.BRAM {
		bram := &cfg.BRAM[k]
		if !bram.Prom {
			continue
		}
		if bram.Data_width > 8 {
			return fmt.Errorf("PROM BRAM blocks must be 8-bit wide or less but BRAM %s requires %d bits", bram.Name, bram.Data_width)
		}
		if bram.Data_width > 8 {
			return fmt.Errorf("PROM BRAM blocks must be 8-bit wide or less but BRAM %s requires %d bits", bram.Name, bram.Data_width)
		}
		if bram.Dout == "" {
			bram.Dout = bram.Name + "_data"
		}
		prom_cnt++
	}
	return nil
}

func fill_implicit_ports(cfg *MemConfig) {
	implicit := make(map[string]bool)
	// get implicit names
	for _, bank := range cfg.SDRAM.Banks {
		for _, each := range bank.Buses {
			if each.Addr == "" {
				implicit[each.Name+"_addr"] = true
			}
			if each.Cs == "" {
				implicit[each.Name+"_cs"] = true
			}
			if each.Din == "" {
				implicit[each.Name+"_din"] = true
			}
			implicit[each.Name+"_data"] = true
		}
	}
	// Add some other ports
	for _, each := range []string{"LVBL", "LHBL", "HS", "VS"} {
		implicit[each] = true
	}
	// fmt.Println("Implicit ports:\n",implicit)
	// get explicit names in SDRAM/BRAM buses and added to the port list
	// ports keep the order in which they are found
	all := make(map[string]Port)
	order := make([]string, 0, 64)
	set := func(p Port) {
		if _, fnd := all[p.Name]; !fnd {
			order = append(order, p.Name)
		}
		all[p.Name] = p
	}
	add := func(p Port) {
		if p.Name == "" {
			return
		}
		if p.Name[0] >= '0' && p.Name[0] <= '9' {
			return
		} // not a name
		if p.Name[0] == '{' {
			return
		} // ignore compound buses
		// remove the brackets
		k := strings.Index(p.Name, "[")
		if k >= 0 {
			p.Name = p.Name[0:k]
		}
		if t, _ := implicit[p.Name]; t {
			return
		}
		old, fnd := all[p.Name]
		if cfg.verbose {
			fmt.Printf("Adding port: %s\n", p.Name)
		}
		if fnd {
			if old.Input || p.Input { // overwrite if the port should be an input
				// required for JTKARNOV's objram_dout signal, which comes from one
				// BRAM and is used on another and is also an input to the game
				p.Input = true
				set(p)
			}
		} else {
			set(p)
		}
	}
	for _, each := range cfg.Ports {
		set(each)
	}
	for _, bank := range cfg.SDRAM.Banks {
		for _, each := range bank.Buses {
			if each.Transform {
				add(Port{Name: each.Name + "_pre_addr", MSB: 24, Input: true})
				add(Port{Name: each.Name + "_post_addr", MSB: 24})
			}
			if each.Cs != "" {
				add(Port{Name: each.Cs})
			}
			if each.Dsn != "" {
				add(Port{Name: each.Dsn, MSB: 1})
			}
			if each.Din != "" {
				add(Port{Name: each.Din, MSB: each.Data_width - 1})
			}
		}
	}
	for k, _ := range cfg.BRAM {
		each := &cfg.BRAM[k]
		bram_rom := !each.Rw && !each.Dual_port.Rw // BRAM used as ROM
		if each.Addr == "" {
			each.Addr = each.Name + "_addr"
		}
		if each.Rw {
			if each.Din == "" {
				each.Din = each.Name + "_din"
			}
		} else {
			each.Din = fmt.Sprintf("%d'd0", each.Data_width)
		}
		if each.We == "" && each.Rw {
			each.We = each.Name + "_we"
		}
		if each.Dout == "" {
			if bram_rom {
				each.Dout = each.Name + "_data"
			} else {
				each.Dout = each.Name + "_dout"
			}
		}
		add(Port{
			Name: each.Addr,
			MSB:  each.Addr_width - 1,
			LSB:  each.Data_width >> 4, // 8->0, 16->1
		})
		add(Port{
			Name: each.Din,
			MSB:  each.Data_width - 1,
		})
		add(Port{
			Name:  each.Dout,
			Input: true,
			MSB:   each.Data_width - 1,
		})
		if each.Rw {
			name := each.Name + "_we"
			if each.We != "" {
				name = each.We
			}
			we_port := Port{Name: name}
			if width := each.Data_width >> 3; width > 1 {
				we_port.MSB = width - 1
			}
			add(we_port)
		}
		if each.Dual_port.Name != "" {
			if each.Dual_port.Addr == "" {
				each.Dual_port.Addr = each.Dual_port.Name + "_addr"
			}
			if each.Dual_port.Dout == "" {
				each.Dual_port.Dout = each.Name + "2" + each.Dual_port.Name + "_data"
			}
			if each.Dual_port.Din == "" {
				each.Dual_port.Din = each.Dual_port.Name + "_dout"
			}
			add(Port{
				Name: each.Dual_port.Addr,
				MSB:  each.Addr_width - 1,
				LSB:  each.Data_width >> 4, // 8->0, 16->1
			})
			if each.Dual_port.Rw {
				add(Port{
					Name: each.Dual_port.Din,
					MSB:  each.Data_width - 1,
				})
				if each.Dual_port.We != "" {
					add(Port{
						Name: each.Dual_port.We,
						MSB:  (each.Data_width >> 3) - 1,
					})
				}
			} else {
				each.Dual_port.Din = fmt.Sprintf("%d'd0", each.Data_width)
				each.Dual_port.We = fmt.Sprintf("%d'd0", each.Data_width>>3)
			}
			add(Port{
				Name:  each.Dual_port.Dout,
				MSB:   each.Data_width - 1,
				Input: true,
			})
			// Fill the rest
			if strings.Index(each.Dual_port.Addr, "[") >= 0 {
				each.Dual_port.AddrFull = each.Dual_port.Addr
			} else {
				each.Dual_port.AddrFull = fmt.Sprintf("%s[%d:%d]", each.Dual_port.Addr, each.Addr_width-1, each.Data_width>>4)
			}
		}
	}
	cfg.Ports = make([]Port, 0, len(all))
	for _, name := range order {
		cfg.Ports = append(cfg.Ports, all[name])
	}
}
