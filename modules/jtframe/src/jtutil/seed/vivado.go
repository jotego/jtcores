// SPDX-License-Identifier: GPL-3.0-or-later

package seed

import (
	"fmt"
	"os"
	"strconv"
	"strings"
)

func vivadoTiming(dir string) seed_timing {
	timing := seed_timing{setup: "n/a", hold: "n/a", recovery: "n/a"}
	report, err := find_seed_report(dir, "_timing_summary_postroute_physopted.rpt")
	if err != nil {
		return timing
	}
	data, err := os.ReadFile(report)
	if err != nil {
		return timing
	}
	// Only the design summary starts with WNS. The clock tables that
	// follow it have an extra column. WPWS is pulse width, not recovery.
	lines := strings.Split(string(data), "\n")
	for i, line := range lines {
		if strings.HasPrefix(strings.TrimSpace(line), "WNS(ns)") && strings.Contains(line, "WHS(ns)") && i+2 < len(lines) {
			fields := strings.Fields(lines[i+2])
			if len(fields) >= 5 {
				timing.setup = min_seed_slack(timing.setup, fields[0])
				timing.hold = min_seed_slack(timing.hold, fields[4])
			}
			break
		}
	}
	return timing
}

func vivadoStats(dir string) (seed_stats, error) {
	report, err := find_seed_report(dir, "_utilization_placed.rpt")
	if err != nil {
		return seed_stats{}, err
	}
	data, err := os.ReadFile(report)
	if err != nil {
		return seed_stats{}, err
	}
	var stats seed_stats
	for line := range strings.Lines(string(data)) {
		cols := strings.Split(line, "|")
		if len(cols) < 8 {
			continue
		}
		name := strings.Trim(strings.TrimSpace(cols[1]), "*")
		if name != "Slice LUTs" && name != "Block RAM Tile" {
			continue
		}
		used, e1 := strconv.ParseFloat(strings.TrimSpace(cols[2]), 64)
		total, e2 := strconv.ParseFloat(strings.TrimSpace(cols[5]), 64)
		if e1 != nil || e2 != nil || total <= 0 {
			return stats, fmt.Errorf("invalid %s usage in %s", name, report)
		}
		pct := fmt.Sprintf("%.2f%%", 100*used/total)
		if name == "Slice LUTs" {
			stats.le = pct
		} else {
			stats.bram = pct
			stats.free_bram = total - used
		}
	}
	if stats.le == "" || stats.bram == "" {
		return stats, fmt.Errorf("missing LUT or block RAM usage in %s", report)
	}
	return stats, nil
}
