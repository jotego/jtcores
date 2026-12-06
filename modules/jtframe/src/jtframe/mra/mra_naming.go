/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"

	. "jotego/jtframe/xmlnode"
)

func rm_spsp(a string) string {
	re := regexp.MustCompile(" +")
	return re.ReplaceAllString(a, " ") // Remove duplicated spaces
}

// //////////////////////////////////////////////////////////////////////
func fix_filename(filename string) string {
	x := strings.ReplaceAll(filename, "World?", "World")
	x = rm_spsp(x)
	return strings.ReplaceAll(x, "?", "x")
}

func is_main(machine *MachineXML, mra_cfg Mame2MRA) bool {
	if machine.Cloneof == "" {
		return true
	}
	return slices.Contains(mra_cfg.Parse.Main_setnames, machine.Name)
}

func make_mra_filename(args *Args, machine *MachineXML, mra_cfg Mame2MRA, game_name string, parent_names map[string]string) (string, error) {
	if args.cur_alt_version != "" {
		alt_parent_dir := get_alt_patch_dir(args, machine, mra_cfg, parent_names)
		err := os.MkdirAll(alt_parent_dir, 0775)
		if err != nil && !os.IsExist(err) {
			return "", err
		}
		if mra_cfg.patch_variant(args.cur_alt_version).Altversion != "" {
			return filepath.Join(alt_parent_dir, fmt.Sprintf("%s (%s).mra", fix_filename(game_name), args.cur_alt_version)), nil
		}
		return filepath.Join(alt_parent_dir, fmt.Sprintf("(%s)%s.mra", args.cur_alt_version, fix_filename(game_name))), nil
	}
	alt_parent_dir := get_alt_parent_dir(args, machine, mra_cfg, parent_names)
	fname := args.outdir
	if alt_parent_dir != args.altdir {
		fname = alt_parent_dir
		err := os.MkdirAll(fname, 0775)
		if err != nil && !os.IsExist(err) {
			return "", err
		}
	}
	return fname + "/" + fix_filename(game_name) + ".mra", nil
}

func get_alt_patch_dir(args *Args, machine *MachineXML, mra_cfg Mame2MRA, parent_names map[string]string) string {
	parent_dir := get_alt_parent_dir(args, machine, mra_cfg, parent_names)
	if parent_dir != args.altdir {
		return parent_dir
	}
	group_name := get_altdir_name(machine.Description)
	return filepath.Join(args.altdir, "_"+group_name)
}

func get_alt_parent_dir(args *Args, machine *MachineXML, mra_cfg Mame2MRA, parent_names map[string]string) string {
	main_mra := is_main(machine, mra_cfg)
	if machine.Cloneof == "" || main_mra {
		return args.altdir
	}
	parent_name := parent_names[machine.Cloneof]
	group_name := get_altdir_name(parent_name)
	return filepath.Join(args.altdir, "_"+group_name)
}

func get_altdir_name(parent_name string) string {
	pure_name := strings.ReplaceAll(parent_name, ":", "")
	if k := strings.Index(pure_name, "("); k != -1 {
		pure_name = pure_name[0:k]
	}
	if k := strings.Index(pure_name, " - "); k != -1 {
		left := pure_name[0:k]
		right := pure_name[k+3:]
		if prefer_right_half(right) {
			pure_name = right
		} else {
			pure_name = left
		}
	}
	pure_name = strings.ReplaceAll(pure_name, "/", "") // Prevent the creation of folders!
	pure_name = strings.TrimSpace(pure_name)
	pure_name = rm_spsp(pure_name)
	return pure_name
}

func prefer_right_half(right string) bool {
	return strings.HasPrefix(right, "Turtles in Time")
}

func guess_world_region(name string) string {
	p0 := strings.Index(name, "(")
	if p0 < 0 {
		return "World"
	}
	name = name[p0+1:]
	p1 := strings.Index(name, ")")
	if p1 < 0 {
		return "World"
	}
	name = strings.ToLower(name[:p1])
	regions := []struct{ key, region string }{
		{"world", "World"}, {"japan", "Japan"}, {"euro", "Europe"}, {"asia", "Asia"},
		{"korea", "Korea"}, {"taiwan", "Taiwan"}, {"hispanic", "Hispanic"}, {"brazil", "Brazil"},
	}
	for _, each := range regions {
		if strings.Contains(name, each.key) {
			return each.region
		}
	}
	return "World"
}

func set_rbfname(root *XMLNode, cfg Mame2MRA) *XMLNode {
	return root.AddNode("rbf", cfg.rbf)
}

func mra_name(machine *MachineXML, cfg Mame2MRA) string {
	for _, ren := range cfg.Parse.Rename {
		if ren.Setname == machine.Name {
			return ren.Name
		}
	}
	return machine.Description
}
