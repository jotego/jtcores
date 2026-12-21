/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-6-2026 */

package seed

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"jotego/jtframe/common"
)

type seed_stats struct {
	core      string
	target    string
	sta       string
	le        string
	bram      string
	free_bram float64
}

func (cfg *seed_config) copy_if_best(job seed_job, slack string) (string, error) {
	if !job.pass && !cfg.nosta {
		return "", nil
	}
	value, ok := parse_slack_value(slack)
	if !ok {
		return "", fmt.Errorf("cannot select release output for seed %d: invalid setup slack %q", job.seed, slack)
	}
	if cfg.best_valid {
		if cfg.best_pass && !job.pass {
			return "", nil
		}
		if cfg.best_pass == job.pass && value <= cfg.best_slack {
			return "", nil
		}
	}
	if cfg.tools.publish != nil {
		if e := cfg.tools.publish(job.builddir); e != nil {
			return "", fmt.Errorf("publish seed %d: %w", job.seed, e)
		}
	} else if e := cfg.release.copy_rbf(job); e != nil {
		return "", e
	}
	if e := cfg.write_stats(job, slack); e != nil {
		return "", fmt.Errorf("write stats for seed %d: %w", job.seed, e)
	}
	cfg.best_slack = value
	cfg.best_valid = true
	cfg.best_pass = job.pass
	if cfg.tools.publish != nil {
		return ", build and stats copied to release", nil
	}
	return ", RBF and stats copied to release", nil
}

func (info seed_release) copy_rbf(job seed_job) error {
	src := info.source_rbf(job.builddir)
	if _, e := os.Stat(src); e != nil {
		return fmt.Errorf("missing RBF for seed %d: %w", job.seed, e)
	}
	dst := info.release_rbf()
	e := copy_file(src, dst)
	if e != nil {
		return fmt.Errorf("copy RBF for seed %d: %w", job.seed, e)
	}
	return nil
}

func (cfg *seed_config) write_stats(job seed_job, slack string) error {
	read := cfg.tools.stats
	if read == nil {
		read = read_seed_stats
	}
	stats, e := read(job.builddir)
	if e != nil {
		return e
	}
	if stats.sta == "" {
		stats.sta = slack + "ns"
	}
	stats.core = cfg.release.rbf_name()
	stats.target = cfg.release.target
	return write_seed_stats(cfg.release.stats_file(), stats)
}

// jtcore owns the package layout. Each line maps a build file to its path
// under release/, so adding a new board does not require another copy rule.
func publish_release(builddir string) error {
	root, err := common.Root()
	if err != nil {
		return err
	}
	data, err := os.ReadFile(filepath.Join(builddir, ".jtcore-release"))
	if err != nil {
		return err
	}
	for _, line := range strings.Split(strings.TrimSuffix(string(data), "\n"), "\n") {
		src, dst, ok := strings.Cut(line, "\t")
		if !ok || !filepath.IsLocal(src) || !filepath.IsLocal(dst) {
			return fmt.Errorf("invalid jtcore release entry %q", line)
		}
		if err := copy_file(filepath.Join(builddir, src), filepath.Join(root, "release", dst)); err != nil {
			return err
		}
	}
	return nil
}

func read_seed_stats(builddir string) (seed_stats, error) {
	fit, e := find_seed_report(builddir, ".fit.rpt")
	if e != nil {
		return seed_stats{}, e
	}
	data, e := os.ReadFile(fit)
	if e != nil {
		return seed_stats{}, e
	}
	_, _, le_percent, ok := parse_seed_usage(string(data), seed_le_re)
	if !ok {
		return seed_stats{}, fmt.Errorf("cannot find logic-element usage in %s", fit)
	}
	bram_used, bram_total, bram_percent, ok := parse_seed_usage(string(data), seed_bram_re)
	if !ok {
		return seed_stats{}, fmt.Errorf("cannot find BRAM-block usage in %s", fit)
	}
	sta, e := find_seed_report(builddir, ".sta.rpt")
	if e != nil {
		return seed_stats{}, e
	}
	data, e = os.ReadFile(sta)
	if e != nil {
		return seed_stats{}, e
	}
	setup := parse_seed_timing(string(data)).setup
	if setup == "n/a" {
		return seed_stats{}, fmt.Errorf("cannot find setup slack in %s", sta)
	}
	return seed_stats{
		sta:       setup + "ns",
		le:        fmt.Sprintf("%d%%", le_percent),
		bram:      fmt.Sprintf("%d%%", bram_percent),
		free_bram: float64(bram_total - bram_used),
	}, nil
}

func find_seed_report(builddir, extension string) (string, error) {
	var report string
	e := filepath.WalkDir(builddir, func(fname string, d os.DirEntry, e error) error {
		if e != nil {
			return e
		}
		if !d.IsDir() && strings.HasSuffix(fname, extension) {
			if report != "" {
				return fmt.Errorf("multiple %s reports under %s", extension, builddir)
			}
			report = fname
		}
		return nil
	})
	if e != nil {
		return "", e
	}
	if report == "" {
		return "", fmt.Errorf("missing %s report under %s", extension, builddir)
	}
	return report, nil
}

func parse_seed_usage(text string, re *regexp.Regexp) (int, int, int, bool) {
	match := re.FindStringSubmatch(text)
	if match == nil {
		return 0, 0, 0, false
	}
	used, e := strconv.Atoi(strings.ReplaceAll(match[1], ",", ""))
	if e != nil {
		return 0, 0, 0, false
	}
	total, e := strconv.Atoi(strings.ReplaceAll(match[2], ",", ""))
	if e != nil || total == 0 {
		return 0, 0, 0, false
	}
	percent, e := strconv.Atoi(match[3])
	if e != nil {
		return 0, 0, 0, false
	}
	return used, total, percent, true
}

func write_seed_stats(fname string, stats seed_stats) error {
	e := os.MkdirAll(filepath.Dir(fname), 0775)
	if e != nil {
		return e
	}
	text := fmt.Sprintf("- core: %s\n  target: %s\n  sta: %s\n  LE: %s\n  BRAM: %s\n  Free-BRAM: %g\n", stats.core, stats.target, stats.sta, stats.le, stats.bram, stats.free_bram)
	return os.WriteFile(fname, []byte(text), 0664)
}

func (cfg *seed_config) release_info() (seed_release, error) {
	info := seed_release{core: cfg.core(), target: default_target()}
	for k := 0; k < len(cfg.jtcore_args); k++ {
		each := cfg.jtcore_args[k]
		switch each {
		case "--target", "-t":
			k++
			if k >= len(cfg.jtcore_args) {
				return info, fmt.Errorf("missing target after %s", each)
			}
			info.target = cfg.jtcore_args[k]
		case "--credits", "--quicker", "-qq", "-mr", "-mrq":
			info.target = "mister"
		default:
			if after, ok := strings.CutPrefix(each, "--target="); ok {
				info.target = after
			} else if target, ok := info.target_from_arg(each); ok {
				info.target = target
			}
		}
	}
	if info.core == "" {
		return info, fmt.Errorf("cannot determine core name")
	}
	info.core = strings.ToLower(info.core)
	return info, nil
}

func default_target() string {
	if target := os.Getenv("TARGET"); target != "" {
		return target
	}
	return "mist"
}

func (info seed_release) target_exists(target string) bool {
	root, e := common.Root()
	if e != nil {
		return false
	}
	_, e = os.Stat(filepath.Join(root, "modules", "jtframe", "target", target))
	return e == nil
}

func (info seed_release) target_from_arg(arg string) (string, bool) {
	if !strings.HasPrefix(arg, "-") || strings.HasPrefix(arg, "--") {
		return "", false
	}
	target := strings.TrimPrefix(arg, "-")
	if !info.target_exists(target) {
		return "", false
	}
	return target, true
}

func (info seed_release) source_rbf(output string) string {
	base := output
	name := info.rbf_name() + ".rbf"
	if info.is_mister_target() || info.target == "neptuno" {
		base = filepath.Join(base, "output_files")
	}
	if info.target == "pocket" {
		return filepath.Join(base, name+"_r")
	}
	return filepath.Join(base, name)
}

func (info seed_release) release_rbf() string {
	root, e := common.Root()
	if e != nil {
		return ""
	}
	if info.target == "pocket" {
		return filepath.Join(root, "release", "pocket", "raw", "Cores", "jotego."+info.rbf_name(), info.rbf_name()+".rbf_r")
	}
	return filepath.Join(root, "release", info.target, info.rbf_name()+".rbf")
}

func (info seed_release) stats_file() string {
	root, e := common.Root()
	if e != nil {
		return ""
	}
	return filepath.Join(root, "release", info.target, info.rbf_name()+".yml")
}

func (info seed_release) rbf_name() string {
	if info.rbf != "" {
		return info.rbf
	}
	return "jt" + info.core
}

func (info seed_release) is_mister_target() bool {
	switch info.target {
	case "mister":
		return true
	}
	return false
}

func copy_file(src, dst string) error {
	if e := os.MkdirAll(filepath.Dir(dst), 0775); e != nil {
		return e
	}
	return common.CopyFile(src, dst, 0666)
}
