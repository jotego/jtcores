/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-8-2022 */

package files

import (
	"fmt"
	// "log"
	"os"
	"path/filepath"
	"slices"
	"sort"
	"strings"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
	"jotego/jtframe/ucode"

	"gopkg.in/yaml.v2"
)

// file_list holds the state of one run, so Run can be called again
type file_list struct {
	args   Args
	parsed []string
}

func Run(args Args) error {
	fl := file_list{args: args, parsed: make([]string, 0, 128)}
	return fl.run()
}

func (fl *file_list) run() error {
	e := fl.prepare_macros()
	if e != nil {
		return e
	}
	filenames, e := fl.parse_yaml_file(common.ConfigFilePath(fl.args.Corename, "files.yaml"))
	if e != nil {
		return e
	}
	jtframe_cfg := common.FrameworkPath("cfg", "files.yaml")
	all_jtframe, e := fl.parse_yaml_file(jtframe_cfg)
	if e != nil {
		return e
	}
	filenames = merge(filenames, all_jtframe)
	target_files, e := fl.collect_target()
	if e != nil {
		return e
	}
	filenames = merge(filenames, target_files)
	if mem_file := fl.get_mem_file(); mem_file != "" {
		filenames = append(filenames, mem_file)
	}
	if header_file := fl.get_header_file(); header_file != "" {
		filenames = merge(filenames, []string{header_file})
	}
	if fl.args.Rel {
		if e = make_relative_to_cwd(filenames); e != nil {
			return e
		}
	}
	return fl.dump_files(filenames)
}

func (fl *file_list) prepare_macros() error {
	arg_macros := strings.Split(fl.args.AddMacro, ",")
	return macros.MakeMacrosWithout(fl.args.Corename, fl.args.Target, fl.args.Discard, arg_macros...)
}

func (fl *file_list) collect_target() ([]string, error) {
	if fl.args.Target == "" {
		return nil, nil
	}
	target_cfg := fl.get_target_cfg_filepath("files.yaml")
	files, e := fl.parse_yaml_file(target_cfg)
	if e != nil {
		return nil, e
	}

	var sim_files []string
	if fl.args.Format == "sim" {
		sim_cfg := fl.get_target_cfg_filepath("sim.yaml")
		sim_files, e = fl.parse_yaml_file(sim_cfg)
		if e != nil {
			return nil, e
		}
	}
	return merge(files, sim_files), nil
}

func (fl *file_list) get_target_cfg_filepath(filename string) string {
	return common.FrameworkPath("target", fl.args.Target, "cfg", filename)
}

func merge(a, b []string) []string {
	new_in_b := values_not_in_first(a, b)
	return append(a, new_in_b...)
}

func (fl *file_list) get_mem_file() string {
	cwd, _ := os.Getwd()
	memcfg := common.ConfigFilePath(fl.args.Corename, "mem.yaml")
	if !common.FileExists(memcfg) {
		return ""
	}
	game_file := macros.Get("GAMETOP") + ".v"
	if fl.args.Target != "" && !fl.args.Local {
		syn_folder := common.CorePath(fl.args.Corename, fl.args.Target)
		syn_folder, _ = filepath.Rel(cwd, syn_folder)
		game_file = filepath.Join(syn_folder, game_file)
	}
	game_file = filepath.Join(cwd, game_file)
	return game_file
}

func (fl *file_list) get_header_file() string {
	header_file := common.CorePath(fl.args.Corename, "hdl", "jt"+fl.args.Corename+"_header.v")
	if !common.FileExists(header_file) {
		return ""
	}
	return header_file
}

func make_relative_to_cwd(filenames []string) (e error) {
	cwd, _ := os.Getwd()
	for k, _ := range filenames {
		filenames[k], e = filepath.Rel(cwd, filenames[k])
	}
	return e
}

func (fl *file_list) parse_yaml_file(filepath string) (filepaths []string, e error) {
	newfiles, order, e := fl.readin_yaml(filepath)
	if e != nil {
		return nil, e
	}
	e = make_ucode(newfiles, order)
	if e != nil {
		return nil, e
	}
	filepaths, e = fl.find_paths(newfiles, order)
	if e != nil {
		return nil, fmt.Errorf("%w while parsing %s", e, filepath)
	}
	return filepaths, nil
}

// readin_yaml returns the file contents and the path aliases in document order
func (fl *file_list) readin_yaml(filename string) (JTFiles, []string, error) {
	buf, e := os.ReadFile(filename)
	if e != nil {
		return nil, nil, fmt.Errorf("jtframe files: cannot open referenced file %s\n%w", filename, e)
	}
	fl.parsed = append(fl.parsed, filename)
	jtfiles, e := unmarshall(buf)
	if e != nil {
		return nil, nil, fmt.Errorf("While parsing file %s, %w", filename, e)
	}
	order, e := alias_order(buf)
	if e != nil {
		return nil, nil, fmt.Errorf("While parsing file %s, %w", filename, e)
	}
	return jtfiles, order, nil
}

func unmarshall(buf []byte) (JTFiles, error) {
	var newfiles JTFiles
	e := common.UnmarshalYAML(buf, &newfiles)
	if e != nil {
		return nil, fmt.Errorf("YAML error: %w", e)
	}
	return newfiles, nil
}

func alias_order(buf []byte) (order []string, e error) {
	var doc yaml.MapSlice
	e = yaml.Unmarshal(buf, &doc)
	if e != nil {
		return nil, fmt.Errorf("YAML error: %w", e)
	}
	order = make([]string, 0, len(doc))
	for _, item := range doc {
		// fmt.Sprint gives the same text as a string key; a key of another
		// type that does not match a JTFiles key only goes to the sorted tail
		order = append(order, fmt.Sprint(item.Key))
	}
	return order, nil
}

// ordered_aliases lists the keys of jtfile following order. Keys missing
// in order go at the end, sorted, so the result never depends on map order
func ordered_aliases(jtfile JTFiles, order []string) (aliases []string) {
	aliases = make([]string, 0, len(jtfile))
	for _, alias := range order {
		if _, found := jtfile[alias]; !found {
			continue
		}
		if slices.Contains(aliases, alias) {
			continue
		}
		aliases = append(aliases, alias)
	}
	missing := make([]string, 0, len(jtfile))
	for alias := range jtfile {
		if !slices.Contains(aliases, alias) {
			missing = append(missing, alias)
		}
	}
	sort.Strings(missing)
	return append(aliases, missing...)
}

func (fl *file_list) find_paths(jtfile JTFiles, order []string) (filepaths []string, e error) {
	filepaths = make([]string, 0, 32)
	for _, path_alias := range ordered_aliases(jtfile, order) {
		content := jtfile[path_alias]
		basepath, e := get_base_path(path_alias)
		if e != nil {
			return nil, e
		}
		newfiles, e := get_content_files(basepath, content)
		if e != nil {
			return nil, e
		}
		filepaths, e = fl.append_or_expand(filepaths, newfiles)
		if e != nil {
			return nil, e
		}
		// different_files:=values_not_in_first(filepaths,newfiles)
		// filepaths=append(filepaths,different_files...)
	}
	return filepaths, nil
}

func (fl *file_list) append_or_expand(oldfiles, newfiles []string) (merged []string, e error) {
	merged = make([]string, len(oldfiles), len(oldfiles)+len(newfiles))
	copy(merged, oldfiles)
	for _, filename := range newfiles {
		if slices.Contains(merged, filename) {
			continue
		}
		expanded, e := fl.expand_references(filename)
		if e != nil {
			return nil, e
		}
		for _, each := range expanded {
			if slices.Contains(merged, each) {
				continue
			}
			merged = append(merged, each)
		}
	}
	return merged, nil
}

func (fl *file_list) expand_references(filename string) ([]string, error) {
	if filepath.Ext(filename) != ".yaml" {
		return []string{filename}, nil
	}
	if slices.Contains(fl.parsed, filename) {
		return nil, nil
	}
	return fl.parse_yaml_file(filename)
}

func get_base_path(name string) (basepath string, e error) {
	if name == "." {
		return ".", nil
	}
	if basepath, found := is_core(name); found {
		return basepath, nil
	}
	if basepath, found := is_module(name); found {
		return basepath, nil
	}
	return "", fmt.Errorf("Cannot resolve path alias %s meaningfully", name)
}

func is_core(name string) (string, bool) {
	return is_in_folder(name, common.CoresDir())
}

func is_module(name string) (string, bool) {
	return is_in_folder(name, os.Getenv("MODULES"))
}

func is_in_folder(name, folder string) (string, bool) {
	full_path := filepath.Join(folder, name)
	if common.FileExists(full_path) {
		return full_path, true
	}
	return "", false
}

func get_content_files(basepath string, all_entries []FileList) (filepaths []string, e error) {
	filepaths = make([]string, 0, 32)
	// dummy entry so the for loop runs
	if len(all_entries) == 0 {
		all_entries = []FileList{
			FileList{},
		}
	}
	for _, entry := range all_entries {
		if !entry.Enabled() {
			continue
		}
		entry = fill_defaults(entry)
		if e := validate(entry); e != nil {
			return nil, e
		}
		entry.Get, e = expand_glob(basepath, entry)
		if e != nil {
			return nil, e
		}
		newfiles, e := find_files_in_path(basepath, entry)
		if e != nil {
			return nil, e
		}
		different_files := differences(filepaths, newfiles)
		filepaths = append(filepaths, different_files...)
	}
	return filepaths, nil
}

func fill_defaults(entry FileList) FileList {
	var empty UcDesc
	if entry.Ucode == empty && len(entry.Get) == 0 {
		entry.Get = []string{"files.yaml"}
	}
	return entry
}

func validate(entry FileList) (e error) {
	for _, filename := range entry.Get {
		basename := filepath.Base(filename)
		if basename != filename {
			return fmt.Errorf("File entries cannot contain folder names: %s", filename)
		}
	}
	return nil
}

func expand_glob(basepath string, entry FileList) (expanded []string, e error) {
	expanded = make([]string, 0, len(entry.Get))
	for _, filename := range entry.Get {
		filename = entry.make_path(basepath, filename)
		matches, e := filepath.Glob(filename)
		if e != nil {
			return nil, e
		}
		if len(matches) == 0 {
			return nil, fmt.Errorf("%s did not match any file", filename)
		}
		short_names := basenames(matches)
		expanded = append(expanded, short_names...)
	}
	return expanded, nil
}

func basenames(all_names []string) (based []string) {
	based = make([]string, 0, len(all_names))
	for _, name := range all_names {
		based = append(based, filepath.Base(name))
	}
	return based
}

// func change_dir(ref_filepath string, filenames []string) []string {
// 	basename
// }

func (entry FileList) make_path(basepath, filename string) string {
	subfolder := subfolder_for_ext(filename)
	full_path := filepath.Join(basepath, subfolder, entry.From, filename)
	return full_path
}

func subfolder_for_ext(filename string) string {
	subfolder := ""
	switch filepath.Ext(filename) {
	case ".yaml":
		subfolder = "cfg"
	case ".sdc", ".qip":
		subfolder = "syn"
	case ".v", ".sv", ".vhd":
		subfolder = "hdl"
	}
	return subfolder
}

func find_files_in_path(basepath string, filelist FileList) (filepaths []string, e error) {
	// unless/when
	filepaths = make([]string, len(filelist.Get))
	for k, newfile := range filelist.Get {
		filepaths[k] = filelist.make_path(basepath, newfile)
	}
	return filepaths, nil
}

func differences(a, b []string) (diff []string) {
	make_paths_abs(a)
	make_paths_abs(b)
	diff = make([]string, 0, len(a)+len(b))
	for _, path := range a {
		if slices.Contains(diff, path) {
			continue
		}
		diff = append(diff, path)
	}
	for _, path := range b {
		if slices.Contains(diff, path) {
			continue
		}
		diff = append(diff, path)
	}
	return diff
}

func values_not_in_first(a, b []string) (diff []string) {
	make_paths_abs(a)
	make_paths_abs(b)
	diff = make([]string, 0, len(b))
	for _, path := range b {
		if slices.Contains(a, path) {
			continue
		}
		diff = append(diff, path)
	}
	return diff
}

func make_paths_abs(paths []string) {
	cwd, _ := os.Getwd()
	for k, newpath := range paths {
		if !filepath.IsAbs(newpath) {
			newpath = filepath.Join(cwd, newpath)
		}
		clean := filepath.Clean(newpath)
		paths[k] = clean
	}
}

func make_ucode(files JTFiles, order []string) error {
	for _, path_alias := range ordered_aliases(files, order) {
		content := files[path_alias]
		// basepath, e := get_base_path(path_alias); if e!=nil { return nil,e }
		for _, entry := range content {
			uc := entry.Ucode
			if uc.Src == "" {
				continue
			}
			e := ucode.Make(path_alias, uc.Src, ucode.Options{Output: uc.Output})
			if e != nil {
				return e
			}
		}
	}
	return nil
}

func (fl *file_list) dump_files(filenames []string) error {
	switch fl.args.Format {
	case "syn", "qip":
		if fl.args.Format == "syn" && fl.args.Target == "gamebub" {
			return dumpGamebub(fl.args.Corename, filenames)
		}
		return fl.dump_qip(filenames)
	case "sim":
		return dump_sim(filenames)
	case "plain":
		return dump_plain(filenames)
	default:
		return fmt.Errorf("Unknown dump format %s", fl.args.Format)
	}
}
