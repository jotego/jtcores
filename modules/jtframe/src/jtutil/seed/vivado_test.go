// SPDX-License-Identifier: GPL-3.0-or-later

package seed

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestVivadoSeedRelease(t *testing.T) {
	root := seed_export_root(t)
	t.Setenv("JTFRAME", filepath.Join("..", "..", ".."))
	t.Setenv("JTFRAME_SOURCE_COMMIT", "1234567")
	t.Setenv("CORES", filepath.Join(root, "cores"))
	core := filepath.Join(root, "cores", "probe", "cfg")
	if err := os.MkdirAll(core, 0755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(core, "macros.def"), []byte("CORENAME=JTPROBE\nJTFRAME_WIDTH=256\nJTFRAME_HEIGHT=224\nJTFRAME_PXLCLK=6\n"), 0600); err != nil {
		t.Fatal(err)
	}
	cfg := seed_config{jtcore_args: []string{"probe", "-t", "gamebub", "--nodbg"}, max_trials: 8}
	if err := cfg.prepare(); err != nil {
		t.Fatal(err)
	}
	if cfg.max_trials != 1 {
		t.Fatalf("got %d trials for a fixed seed", cfg.max_trials)
	}
	job := seed_job{seed: cfg.next_seed(), builddir: t.TempDir(), pass: true}
	if job.seed != 1 {
		t.Fatalf("got seed %d, want the default seed", job.seed)
	}
	const timing = `
    WNS(ns) TNS(ns) TNS Failing Endpoints TNS Total Endpoints WHS(ns) THS(ns)
    ------- ------- --------------------- ------------------- ------- -------
      0.875   0.000                     0               17017   0.035   0.000
Clock WNS(ns) TNS(ns) TNS Failing Endpoints TNS Total Endpoints WHS(ns) THS(ns)
`
	const usage = `
| Slice LUTs      | 10506 | 0 | 0 | 63400 | 16.57 |
| Block RAM Tile  |  57.5 | 0 | 0 |   135 | 42.59 |
`
	const dest = "gamebub/cores/JTFRAME.PROBE/"
	files := map[string]string{
		"probe_timing_summary_routed.rpt":              "Timing constraints are not met.",
		"probe_timing_summary_postroute_physopted.rpt": timing,
		"probe_utilization_placed.rpt":                 usage,
		"top.bit":                                      "bitstream",
		"core.json":                                    "metadata",
		".jtcore-release":                              "top.bit\t" + dest + "jtprobe.bit\ncore.json\t" + dest + "core.json\n",
	}
	for name, data := range files {
		if err := os.WriteFile(filepath.Join(job.builddir, name), []byte(data), 0600); err != nil {
			t.Fatal(err)
		}
	}
	got := cfg.tools.timing(job.builddir)
	if got != (seed_timing{setup: "0.875", hold: "0.035", recovery: "n/a"}) {
		t.Fatalf("unexpected timing %+v", got)
	}
	if _, err := cfg.copy_if_best(job, got.setup); err != nil {
		t.Fatal(err)
	}
	for path, want := range map[string]string{
		dest + "jtprobe.bit":  "bitstream",
		dest + "core.json":    "metadata",
		"gamebub/jtprobe.yml": "sta: 0.875ns\n  LE: 16.57%\n  BRAM: 42.59%\n  Free-BRAM: 77.5\n",
	} {
		data, err := os.ReadFile(filepath.Join(root, "release", path))
		if err != nil || !strings.Contains(string(data), want) {
			t.Fatalf("%s: got %q, err=%v, want %q", path, data, err, want)
		}
	}
}

func TestVivadoIncompleteReports(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "top_timing_summary_postroute_physopted.rpt"), []byte(" WNS(ns) WHS(ns)\n----\n"), 0600); err != nil {
		t.Fatal(err)
	}
	if got := vivadoTiming(dir); got.setup != "n/a" {
		t.Fatalf("accepted incomplete timing: %+v", got)
	}
	if _, err := vivadoStats(dir); err == nil {
		t.Fatal("missing utilization report accepted")
	}
}

func TestSeedReleaseRequiresRelativePaths(t *testing.T) {
	seed_export_root(t)
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "test.rbf"), []byte("rbf"), 0600); err != nil {
		t.Fatal(err)
	}
	for _, entry := range []string{"", "test.rbf", "test.rbf\t../escape.rbf", "../outside\tfoo.rbf", "/absolute\tfoo.rbf"} {
		if err := os.WriteFile(filepath.Join(dir, ".jtcore-release"), []byte(entry), 0600); err != nil {
			t.Fatal(err)
		}
		if err := publish_release(dir); err == nil || !strings.Contains(err.Error(), "invalid jtcore release entry") {
			t.Fatalf("invalid release entry %q, got %v", entry, err)
		}
	}
}
