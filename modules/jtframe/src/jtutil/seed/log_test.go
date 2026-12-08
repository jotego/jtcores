/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 6-12-2026 */

package seed

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func write_log(t *testing.T, name, text string) string {
	path := filepath.Join(t.TempDir(), name)
	if e := os.WriteFile(path, []byte(text), 0644); e != nil {
		t.Fatal(e)
	}
	return path
}

func TestSeedLogReport(t *testing.T) {
	quartus := write_log(t, "quartus.log", "Info: ok\nError (12006): Node instance not found\nError (12007): second\n")
	cases := []struct {
		name, log, want string
		done            bool
	}{
		{"pass", "building\nPASS\n", "", true},
		{"jtcore error", "Log file: " + quartus + "\nERROR: synthesis failed\nFAIL\n",
			"Quartus: Error (12006): Node instance not found | Error (12007): second | ERROR: synthesis failed", true},
		{"bare error", "step one\nstep two\nERROR\n", "ERROR near: step one | step two", false},
		{"bare error only", "ERROR:\n", "ERROR", false},
		{"no result", "step one\n", "", false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			job := seed_job{logname: write_log(t, "jtcore.log", c.log)}
			report := job.log_report()
			if report.done != c.done || report.error_msg != c.want {
				t.Fatalf("got done=%v error=%q, want done=%v error=%q", report.done, report.error_msg, c.done, c.want)
			}
		})
	}
	if report := (seed_job{logname: filepath.Join(t.TempDir(), "missing")}).log_report(); report.done || report.error_msg != "" {
		t.Fatalf("a missing log gave %+v", report)
	}
}

func finished_job(t *testing.T, seed int, shell, log string) seed_job {
	cmd := exec.Command("sh", "-c", shell)
	if e := cmd.Start(); e != nil {
		t.Fatal(e)
	}
	return seed_job{seed: seed, cmd: cmd, logname: write_log(t, "jtcore.log", log), builddir: t.TempDir(), start: time.Now()}
}

func TestSeedWaitBatchErrors(t *testing.T) {
	cfg := &seed_config{}
	jobs := []seed_job{finished_job(t, 1, "exit 1", "ERROR: no core\n")}
	pass, e := cfg.wait_batch(jobs)
	if pass || e == nil || !strings.Contains(e.Error(), "ERROR: no core") {
		t.Fatalf("pass=%v e=%v", pass, e)
	}
	jobs = []seed_job{finished_job(t, 2, "exit 3", "")}
	pass, e = cfg.wait_batch(jobs)
	if pass || e == nil || !strings.Contains(e.Error(), "before PASS/FAIL") || !strings.Contains(e.Error(), "exit status 3") {
		t.Fatalf("pass=%v e=%v", pass, e)
	}
	if cfg.walljobs != 2 {
		t.Fatalf("wall time of %d jobs recorded, want 2", cfg.walljobs)
	}
}
