/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mra

import (
	"bufio"
	"fmt"
	"io"
	"log"
	"os"
	"path/filepath"
	"strings"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
)

func Reduce(xml_in string) error {
	src, e := collect_sources()
	if e != nil {
		return e
	}
	fin, e := os.Open(xml_in)
	if e != nil {
		return e
	}
	defer fin.Close()
	return filter(fin, os.Stdout, src)
}

func collect_sources() ([]string, error) {
	sources := make([]string, 0, 16)
	cores := filepath.Join(os.Getenv("JTROOT"), "cores")
	cores_dir, e := os.ReadDir(cores)
	if e != nil {
		return nil, e
	}
	for _, each := range cores_dir {
		if each.IsDir() && each.Name() != "." {
			core := each.Name()
			blank_target := ""
			toml_path := common.ConfigFilePath(core, "mame2mra.toml")
			def_path := common.ConfigFilePath(core, "macros.def")
			if !common.FileExists(toml_path) {
				continue
			}
			if !common.FileExists(def_path) {
				log.SetFlags(0)
				log.Println("Skipping", each.Name(), " despite having TOML file as .def file was not found")
				continue
			}
			macros.MakeMacros(core, blank_target)
			cfg, e := ParseTomlFile(core)
			if e != nil {
				return nil, e
			}
			sources = append(sources, cfg.Parse.Sourcefile...)
		}
	}
	if Verbose {
		log.SetFlags(0)
		log.Println("Source files:\n", sources)
	}
	return sources, nil
}

// filter copies the machines whose source file matches src, as Extract does
func filter(fin io.Reader, fout io.Writer, src []string) error {
	scan := bufio.NewScanner(fin)
	scan.Buffer(make([]byte, 0, 64*1024), 1024*1024)
	dump := true
	for scan.Scan() {
		line := scan.Text()
		if strings.Contains(line, "<machine") {
			dump = false
			for _, each := range strings.Fields(line) {
				kv := strings.SplitN(each, "=", 2)
				if kv[0] == "sourcefile" && len(kv) > 1 {
					dump = match_sourcefile(src, strings.Trim(kv[1], "\"/>"))
					break
				}
			}
		}
		if dump {
			fmt.Fprintln(fout, line)
		}
		if strings.Contains(line, "</machine>") {
			dump = true
		}
	}
	return scan.Err()
}
