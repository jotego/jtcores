/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-6-2026 */

package seed

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
)

type seed_timing struct {
	setup    string
	hold     string
	recovery string
}

func (cfg *seed_config) record_sta_slack(slack string) {
	value, ok := parse_slack_value(slack)
	if ok && (!cfg.sta_valid || value > cfg.sta_slack) {
		cfg.sta_slack = value
		cfg.sta_valid = true
	}
}

func parse_slack_value(slack string) (float64, bool) {
	value, e := strconv.ParseFloat(slack, 64)
	return value, e == nil
}

func worst_timing_slacks(output string) seed_timing {
	worst := seed_timing{setup: "n/a", hold: "n/a", recovery: "n/a"}
	walk := func(fname string, d os.DirEntry, e error) error {
		if e != nil || d.IsDir() || !strings.HasSuffix(fname, ".sta.rpt") {
			return e
		}
		data, e := os.ReadFile(fname)
		if e != nil {
			return e
		}
		report := parse_seed_timing(string(data))
		worst.setup = min_seed_slack(worst.setup, report.setup)
		worst.hold = min_seed_slack(worst.hold, report.hold)
		worst.recovery = min_seed_slack(worst.recovery, report.recovery)
		return nil
	}
	filepath.WalkDir(output, walk)
	return worst
}

func parse_seed_timing(text string) seed_timing {
	timing := seed_timing{setup: "n/a", hold: "n/a", recovery: "n/a"}
	for _, match := range seed_timing_re.FindAllStringSubmatch(text, -1) {
		switch strings.ToLower(match[1]) {
		case "setup":
			timing.setup = min_seed_slack(timing.setup, match[2])
		case "hold":
			timing.hold = min_seed_slack(timing.hold, match[2])
		case "recovery":
			timing.recovery = min_seed_slack(timing.recovery, match[2])
		}
	}
	return timing
}

func min_seed_slack(current, next string) string {
	value, ok := parse_slack_value(next)
	previous, valid := parse_slack_value(current)
	if ok && (!valid || value < previous) {
		return fmt.Sprintf("%.3f", value)
	}
	return current
}

type jtcore_log_report struct {
	error_msg   string
	error_seen  bool
	done        bool
	last_line   string
	quartus_log string
	context     []string
}

func (job seed_job) log_report() jtcore_log_report {
	report := jtcore_log_report{}
	f, e := os.Open(job.logname)
	if e != nil {
		return report
	}
	defer f.Close()
	scan := bufio.NewScanner(f)
	for scan.Scan() {
		line := scan.Text()
		if strings.TrimSpace(line) != "" {
			report.last_line = strings.TrimSpace(line)
		}
		if match := jtcore_quartus_log_re.FindStringSubmatch(line); match != nil {
			report.quartus_log = match[1]
		}
		report.add_context_line(line)
		if strings.Contains(line, "ERROR") {
			report.error_seen = true
		}
		if msg, found := parse_jtcore_error(line); found && report.error_msg == "" {
			report.error_msg = msg
		}
		if parse_jtcore_done(line) {
			report.done = true
		}
	}
	if report.error_msg == "" && report.error_seen {
		report.error_msg = report.error_context()
	}
	if report.error_msg != "" {
		if detail := quartus_error_context(report.quartus_log); detail != "" {
			report.error_msg = "Quartus: " + detail + " | " + report.error_msg
		}
	}
	return report
}

func quartus_error_context(logname string) string {
	f, e := os.Open(logname)
	if e != nil {
		return ""
	}
	defer f.Close()
	var errors []string
	scan := bufio.NewScanner(f)
	for scan.Scan() {
		line := strings.TrimSpace(scan.Text())
		if !strings.HasPrefix(line, "Error (") {
			continue
		}
		errors = append(errors, line)
		if len(errors) == 3 {
			break
		}
	}
	return strings.Join(errors, " | ")
}

func (report *jtcore_log_report) add_context_line(line string) {
	line = strings.TrimSpace(line)
	if line == "" || parse_jtcore_done(line) || is_bare_jtcore_error(line) {
		return
	}
	report.context = append(report.context, line)
	if len(report.context) > 3 {
		report.context = report.context[1:]
	}
}

func (report jtcore_log_report) error_context() string {
	if len(report.context) == 0 {
		if report.error_seen {
			return "ERROR"
		}
		return report.last_line
	}
	if report.error_seen {
		return "ERROR near: " + strings.Join(report.context, " | ")
	}
	return strings.Join(report.context, " | ")
}

func parse_jtcore_error(line string) (string, bool) {
	line = strings.TrimSpace(line)
	if !strings.Contains(line, "ERROR") || is_bare_jtcore_error(line) {
		return "", false
	}
	return line, true
}

func is_bare_jtcore_error(line string) bool {
	line = strings.TrimSpace(line)
	return line == "ERROR" || line == "ERROR:"
}

func parse_jtcore_done(line string) bool {
	switch strings.TrimSpace(line) {
	case "PASS", "FAIL":
		return true
	}
	return false
}

var seed_timing_re = regexp.MustCompile(`(?i)worst-case\s+(setup|hold|recovery)\s+slack\s+is\s+([-+]?[0-9]+(?:\.[0-9]+)?)`)
var seed_le_re = regexp.MustCompile(`(?mi)^;\s*(?:Total logic elements|Logic utilization \(in ALMs\))\s*;\s*([0-9,]+)\s*/\s*([0-9,]+)\s*\(\s*([0-9]+)\s*%\s*\)`)
var seed_bram_re = regexp.MustCompile(`(?mi)^;\s*(?:M[0-9]+Ks|Total RAM Blocks)\s*;\s*([0-9,]+)\s*/\s*([0-9,]+)\s*\(\s*([0-9]+)\s*%\s*\)`)
var jtcore_quartus_log_re = regexp.MustCompile(`^Log file:\s*(.+)$`)
