/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package update

import (
	"bufio"
	"fmt"
	"jotego/jtframe/common"
	"os"
	"path/filepath"
	"strings"
)

type Customs map[string]string
type Groups map[string]string

type Config struct {
	Git, Nohdmi             bool
	Nosnd, Seed             bool
	Private, Nodbg          bool
	Skip, SkipROM, MainOnly bool
	Group, extra            string
	Stamp, Defs             string
	cores                   []string
	CoreList                string
	Targets                 map[string]bool
	// enabled platforms
	groups  Groups
	customs Customs
}

func make_key(target, core string) string {
	return core + "." + target
}

func parse_cfgfile(cfg *Config, file *os.File) error {
	scanner := bufio.NewScanner(file)
	scanner.Split(bufio.ScanLines)
	linecnt := 0

	var cur_group string
	var cur_custom []string

	const (
		Group_parsing = iota
		Custom_parsing
		Dangling_parsing
	)

	var cur_parsing int
	cur_parsing = Dangling_parsing

	for scanner.Scan() {
		linecnt++
		line := strings.TrimSpace(scanner.Text())
		if len(line) == 0 || line[0] == '#' {
			continue
		}
		if line[0] == '[' {
			idx := strings.Index(line, "]")
			if idx == -1 {
				return fmt.Errorf("jtupdate: Malformed expression at .jtupdate line %d\nBad .jtupdate file", linecnt)
			}
			parts := strings.SplitN(strings.TrimSpace(line[1:idx]), ":", 2)
			if len(parts) == 1 { // Group specification
				_, ok := cfg.groups[parts[0]]
				if ok {
					return fmt.Errorf("jtupdate: error in .jtupdate line %d the group %s had already been defined", linecnt, parts)
				}
				cfg.groups[parts[0]] = ""
				cur_group = parts[0]
				cur_parsing = Group_parsing
			} else {
				// keyword
				switch parts[0] {
				case "custom":
					{
						cur_custom = strings.Split(parts[1], "|")
						cur_parsing = Custom_parsing
					}
				default:
					{
						return fmt.Errorf("jtupdate: error in .jtupdate line %d. Unrecognized keyword %s", linecnt, parts[0])
					}
				}
			}
			continue
		}
		switch cur_parsing {
		case Group_parsing:
			{
				var g string
				g = cfg.groups[cur_group]
				if len(g) == 0 {
					g = line
				} else {
					g = g + "," + line
				}
				cfg.groups[cur_group] = g
			}
		case Custom_parsing:
			{
				s := strings.SplitN(line, " ", 2)
				if len(s) < 2 {
					return fmt.Errorf("jtupdate: error in .jtupdate line %d. Custom command is empty", linecnt)
				}
				for _, t := range cur_custom {
					cfg.customs[make_key(t, s[0])] = s[1]
				}
			}
		default:
			return fmt.Errorf("jtupdate: error in .jtupdate line %d. Dangling text", linecnt)
		}
	}
	return scanner.Err()
}

func dump_output(cfg Config) error {
	var all_cores []string
	if len(cfg.Group) != 0 {
		s, e := cfg.groups[cfg.Group]
		if !e {
			return fmt.Errorf("Specified group cannot be found in .jtupdate file")
		}
		all_cores = strings.Split(s, ",")
	} else {
		all_cores = cfg.cores
	}
	// Update MRA/JSON and sch if needed
	mra_str := "jtframe mra %s"
	sch_str := "jtframe sch %s"
	if cfg.Git {
		mra_str += " --git"
		sch_str += " --git"
	}
	if cfg.SkipROM { // skips ROM saving, but calculates MD5 anyway
		mra_str += " --skipROM --md5"
	}
	if cfg.MainOnly {
		mra_str += " --mainonly"
	}
	mra_str += "\n"
	sch_str += "\n"
	for _, each := range all_cores {
		fmt.Printf(mra_str, each)
		fmt.Printf(sch_str, each)
	}
	// Update the RBF files
	if cfg.Skip {
		return nil
	}
	// Prepare the build macros
	defs := make([]string, 0, 16)
	appendif := func(cond bool, macro ...string) {
		if cond {
			defs = append(defs, macro...)
		}

	}
	appendif(cfg.Defs != "", strings.Split(cfg.Defs, ",")...)
	appendif(cfg.Private, "JTFRAME_OSDCOLOR=(6'h20)")
	appendif(cfg.Nohdmi, "MISTER_DEBUG_NOHDMI", "JTFRAME_NOHQ2X", "MISTER_DISABLE_YC")
	appendif(cfg.Nosnd, "NOSOUND")
	appendif(cfg.Nohdmi || cfg.Nosnd, "JTFRAME_OSD_NOLOGO", "JTFRAME_NOSTA")
	nokey := func(s string) bool { // systems that do not work with jtbeta.zip
		return s == "mist" || s == "sidi"
	}
	for target, valid := range cfg.Targets {
		if !valid {
			continue
		}
		for _, c := range all_cores {
			key := make_key(target, c)
			cmd := "jtcore"
			if cfg.Seed {
				cmd = "jtutil seed --max-trials 6"
			}
			jtcore := fmt.Sprintf("%s %s -%s %s %s", cmd, c, target, cfg.customs[key], cfg.extra)
			if cfg.Stamp != "" {
				jtcore += " --corestamp " + cfg.Stamp
			}
			if cfg.Git {
				jtcore += " --git" // jtcore will define JTFRAME_RELEASE automatically
			}
			if cfg.Nodbg || cfg.Private {
				jtcore += " --nodbg"
			}
			if !cfg.Nodbg && !cfg.Seed && !cfg.Git { // Do not check STA for non-release non-seed runs
				jtcore += " --nosta"
			}
			for _, each := range defs {
				each = strings.TrimSpace(each)
				if strings.Index(each, "JTFRAME_UNLOCKKEY=") == 0 && nokey(target) {
					continue
				}
				if each != "" {
					jtcore += " -d " + each
				}
			}
			fmt.Println(jtcore)
		}
	}
	return nil
}

func require_folder(path string) error {
	if !common.FileExists(path) {
		return fmt.Errorf("jtframe update: ERROR. Cannot access path %s", path)
	}
	return nil
}

func parse_args(cfg *Config, cores_folder string) error {
	for each := range strings.SplitSeq(cfg.CoreList, ",") {
		if each == "" {
			continue
		}
		// try to append name as core
		if e := require_folder(filepath.Join(cores_folder, each, "cfg")); e != nil {
			return e
		}
		cfg.cores = append(cfg.cores, each)
	}
	if cfg.cores == nil {
		// Get all folders in $JTROOT/cores
		folders, err := os.ReadDir(cores_folder)
		if err != nil {
			return fmt.Errorf("jtframe update: %w", err)
		}
		for _, each := range folders {
			if common.FileExists(filepath.Join(cores_folder, each.Name(), "cfg")) {
				cfg.cores = append(cfg.cores, each.Name())
			}
		}
	}
	if cfg.cores == nil {
		return fmt.Errorf("jtframe update: no cores Specified")
	}
	return nil
}

// Run prints the update jobs. The extra arguments go to jtcore
func Run(cfg *Config, extra []string) error {
	cfg.extra = strings.Join(extra, " ")
	cfg.customs = make(Customs)
	cfg.groups = make(Groups)

	cores_folder := common.CoresDir()
	jtroot := os.Getenv("JTROOT")
	for _, path := range []string{jtroot, cores_folder} {
		if e := require_folder(path); e != nil {
			return e
		}
	}
	if e := parse_args(cfg, cores_folder); e != nil {
		return e
	}

	// parse .jtupdate file
	file, err := os.Open(jtroot + "/.jtupdate")
	if err == nil {
		defer file.Close()
		if e := parse_cfgfile(cfg, file); e != nil {
			return e
		}
	}
	return dump_output(*cfg)
}
