/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package seed

import (
	"os"
	"path/filepath"
	"testing"
)

func TestQuartusSeedTargets(t *testing.T) {
	t.Setenv("JTFRAME", filepath.Join("..", "..", ".."))
	for _, target := range []string{"mist", "mister", "sidi128", "pocket"} {
		tools, err := targetToolchain(target)
		if err != nil || tools.fixedSeed != nil || tools.publish != nil {
			t.Fatalf("%s: expected RBF export and selectable seeds, got %+v, %v", target, tools, err)
		}
	}
}

func TestSeedReportFormatIndependentOfSeed(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("JTFRAME", dir)
	if err := os.Mkdir(filepath.Join(dir, "cfg"), 0755); err != nil {
		t.Fatal(err)
	}
	data := `{"default":{"reports":"sta","fixed_seed":0},"other":{"reports":"timing_summary_routed"}}`
	if err := os.WriteFile(filepath.Join(dir, "cfg", "toolchains.json"), []byte(data), 0600); err != nil {
		t.Fatal(err)
	}
	tools, err := targetToolchain("probe")
	if err != nil || tools.fixedSeed == nil || *tools.fixedSeed != 0 {
		t.Fatalf("expected a fixed seed of zero, got %+v, %v", tools, err)
	}
	tools, err = targetToolchain("other")
	if err != nil || tools.fixedSeed != nil {
		t.Fatalf("expected selectable seeds, got %+v, %v", tools, err)
	}
}

func TestSeedSTAAllCorners(t *testing.T) {
	cases := []struct {
		name   string
		report string
		want   string
	}{
		{"positive hot negative cold", "Info (332146): Worst-case setup slack is 0.154\nInfo (332146): Worst-case setup slack is -0.212\nInfo (332146): Worst-case setup slack is 2.100", "-0.212"},
		{"all positive", "Worst-case setup slack is 0.276\nWorst-case setup slack is 0.004\nWorst-case setup slack is 2.653", "0.004"},
		{"worst first", "Worst-case setup slack is -0.466\nWorst-case setup slack is -0.100", "-0.466"},
		{"zero", "Worst-case setup slack is 0.000", "0.000"},
		{"missing setup", "Worst-case hold slack is 0.100", "n/a"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := parse_seed_timing(tc.report).setup; got != tc.want {
				t.Fatalf("got %s, want %s", got, tc.want)
			}
		})
	}
}

func TestSeedTimingAllCorners(t *testing.T) {
	report := "Worst-case setup slack is 0.148\nWorst-case hold slack is -0.027\nWorst-case recovery slack is 0.600\n" +
		"Worst-case setup slack is 0.223\nWorst-case hold slack is 0.083\nWorst-case recovery slack is -0.031\n"
	want := seed_timing{setup: "0.148", hold: "-0.027", recovery: "-0.031"}
	if got := parse_seed_timing(report); got != want {
		t.Fatalf("got %+v, want %+v", got, want)
	}
}

func TestSeedWorstTimingSlacks(t *testing.T) {
	dir := t.TempDir()
	reports := map[string]string{
		"cold.sta.rpt": "Worst-case setup slack is -0.212\nWorst-case hold slack is 0.100\nWorst-case recovery slack is 0.500\n",
		"hot.sta.rpt":  "Worst-case setup slack is 0.004\nWorst-case hold slack is -0.015\nWorst-case recovery slack is 0.200\n",
	}
	for name, text := range reports {
		if e := os.WriteFile(filepath.Join(dir, name), []byte(text), 0600); e != nil {
			t.Fatal(e)
		}
	}
	want := seed_timing{setup: "-0.212", hold: "-0.015", recovery: "0.200"}
	if got := worst_timing_slacks(dir); got != want {
		t.Fatalf("got %+v, want %+v", got, want)
	}
}

func TestSeedTimingMissingValues(t *testing.T) {
	want := seed_timing{setup: "0.100", hold: "n/a", recovery: "n/a"}
	if got := parse_seed_timing("Worst-case setup slack is 0.100"); got != want {
		t.Fatalf("got %+v, want %+v", got, want)
	}
}

func TestSeedNostaTrials(t *testing.T) {
	cases := []struct {
		name       string
		nosta      bool
		max, limit int
		want       int
	}{
		{"nosta capped", true, 8, 2, 2},
		{"nosta below cap", true, 1, 2, 1},
		{"sta untouched", false, 8, 2, 8},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			cfg := &seed_config{nosta: tc.nosta, max_trials: tc.max, nosta_trials: tc.limit}
			cfg.limit_nosta_trials()
			if cfg.max_trials != tc.want {
				t.Fatalf("got %d trials, want %d", cfg.max_trials, tc.want)
			}
		})
	}
}

func TestSeedHopeless(t *testing.T) {
	cases := []struct {
		name        string
		setup, hold string
		want        bool
	}{
		{"design limit, cps1 sdram", "-2.503", "0.211", true},
		{"design limit, narc", "-9.803", "0.243", true},
		{"bad placement, outrun sidi128", "-3.500", "-0.120", false},
		{"bad placement, contra mist", "-3.148", "-0.050", false},
		{"close miss", "-0.600", "0.200", false},
		{"at the limit", "-1.000", "0.100", false},
		{"hold failure only", "0.300", "-0.060", false},
		{"no timing", "n/a", "n/a", false},
		{"no hold value", "-2.000", "n/a", false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := hopeless_seed(seed_timing{setup: tc.setup, hold: tc.hold, recovery: "n/a"}, -1.0)
			if got != tc.want {
				t.Fatalf("got %v, want %v", got, tc.want)
			}
		})
	}
}

func TestSeedGivingUp(t *testing.T) {
	cfg := &seed_config{give_up: 3}
	for k := range 3 {
		if cfg.giving_up() {
			t.Fatalf("gave up after %d hopeless seeds", k)
		}
		cfg.hopeless++
	}
	if !cfg.giving_up() {
		t.Fatal("did not give up after 3 hopeless seeds")
	}
	cfg = &seed_config{give_up: 0, hopeless: 8}
	if cfg.giving_up() {
		t.Fatal("--give-up 0 must disable the rule")
	}
}
