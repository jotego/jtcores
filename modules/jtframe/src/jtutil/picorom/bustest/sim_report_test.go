/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 6-12-2026 */

package bustest

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func write_json(t *testing.T, path string, v any) {
	os.MkdirAll(filepath.Dir(path), 0o775)
	js, _ := json.Marshal(v)
	if e := os.WriteFile(path, js, 0o664); e != nil {
		t.Fatal(e)
	}
}

func TestParseMarkers(t *testing.T) {
	test := fake_test(t)
	s := &Simulation{t: test, dir: t.TempDir()}
	lo, _ := test.MarkWindow()
	at := func(code int) int { return lo + 2*code } // two lanes
	// 16 us per 256 iterations at 16 MHz: one cycle per iteration
	log := fmt.Sprintf("1000,%x\n2000,%x\nnot,a-line\n16002000,%x\n99999999,%x\n20000000,%x\n",
		at(MarkStart), at(MarkCase0), at(MarkCase0+1), at(MarkCase0), at(MarkEnd))
	os.WriteFile(filepath.Join(s.dir, "marker_log.csv"), []byte(log), 0o664)
	res := &SimResult{Rc: 0}
	if e := s.parse_markers(res); e != nil {
		t.Fatal(e)
	}
	if res.Events != 5 || !res.StartSeen || !res.EndSeen || res.FatalSeen {
		t.Errorf("result %+v", res)
	}
	if c := res.Brackets[0].Cycles; c == nil || *c != 1 {
		t.Errorf("the first marker of a code counts: %v", c)
	}
	if res.Brackets[1].Cycles != nil {
		t.Error("bracket 1 has no markers")
	}
	var back SimResult
	if e := read_json(filepath.Join(s.dir, "sim_result.json"), &back); e != nil || back.Events != 5 {
		t.Errorf("sim_result.json: %v %+v", e, back)
	}
}

func TestPatchRom(t *testing.T) {
	test := fake_test(t)
	root := os.Getenv("JTROOT")
	s := &Simulation{t: test, dir: t.TempDir(), cpu: []byte{1, 2, 3, 4}, header: 3}
	if e := s.patch_rom(); e == nil || !strings.Contains(e.Error(), "jtframe mra fake") {
		t.Errorf("missing .rom: %v", e)
	}
	os.MkdirAll(filepath.Join(root, "rom"), 0o775)
	os.WriteFile(filepath.Join(root, "rom", "fakeset.rom"), bytes.Repeat([]byte{0xAA}, 16), 0o664)
	test.Rom.RomOffset, test.Rom.WordSwap = 1, true
	test.Sim.RomPatch = []RomPatch{{Offset: 15, Bytes: []int{0x55}}}
	test.Sim.Download = 12
	if e := s.patch_rom(); e != nil {
		t.Fatal(e)
	}
	got, _ := os.ReadFile(filepath.Join(s.dir, "rom.bin"))
	want := []byte{0xAA, 0xAA, 0xAA, 0xAA, 2, 1, 4, 3, 0xAA, 0xAA, 0xAA, 0xAA}
	if !bytes.Equal(got, want) || s.patched[15] != 0x55 {
		t.Errorf("rom.bin % x, patched[15] %x", got, s.patched[15])
	}
	test.Sim.RomPatch = []RomPatch{{Offset: 15, Bytes: []int{1, 2}}}
	if e := s.patch_rom(); e == nil || !strings.Contains(e.Error(), "outside") {
		t.Errorf("rom_patch past the end: %v", e)
	}
	test.Rom.RomOffset = 11
	if e := s.patch_rom(); e == nil || !strings.Contains(e.Error(), "too short") {
		t.Errorf("program past the end: %v", e)
	}
}

// The original program appears byte-swapped in an SDRAM bank
func TestPatchSdram(t *testing.T) {
	test := fake_test(t)
	root := os.Getenv("JTROOT")
	orig := make([]byte, 512)
	for k := range orig {
		orig[k] = byte(k*13 + 1)
	}
	os.MkdirAll(filepath.Join(root, "rom"), 0o775)
	os.WriteFile(filepath.Join(root, "rom", "fakeset.rom"), orig, 0o664)
	s := &Simulation{t: test, dir: t.TempDir(), cpu: bytes.Repeat([]byte{0x12, 0x34}, 128)}
	if _, e := s.patch_sdram(); e == nil {
		t.Error("no banks: the program cannot be found")
	}
	bank := append(bytes.Repeat([]byte{0}, 64), swap16(orig[:256])...)
	os.WriteFile(filepath.Join(s.dir, "sdram_bank0.bin"), bank, 0o664)
	info, e := s.patch_sdram()
	if e != nil || info["offset"] != 64 || info["order"] != "swapped" {
		t.Fatalf("%v %v", e, info)
	}
	got, _ := os.ReadFile(filepath.Join(s.dir, "sdram_bank0.bin"))
	if !bytes.Equal(got[64:], swap16(s.cpu)) {
		t.Error("the bank must hold the test program in the bank byte order")
	}
}

func TestReport(t *testing.T) {
	test := fake_test(t)
	if _, e := NewReport(test, ""); e == nil || !strings.Contains(e.Error(), "no PCB run") {
		t.Errorf("no runs: %v", e)
	}
	f := func(v float64) *float64 { return &v }
	br := func(c string, v *float64) BracketResult { return BracketResult{Bracket: Bracket{Case: c}, Cycles: v} }
	dir := test.OutDir()
	write_json(t, filepath.Join(dir, "pcb_20260101T000000Z", "pcb_result.json"), PcbResult{Boots: 9})
	write_json(t, filepath.Join(dir, "pcb_20260102T000000Z", "pcb_result.json"), PcbResult{Boots: 1, Complete: true,
		Brackets: []BracketResult{br("baseline", f(26)), br("rom", f(50)), br("rom", f(44)), br("rom", f(46)),
			br("vram", f(60)), br("vram", nil)}})
	write_json(t, filepath.Join(dir, "sim_result.json"), SimResult{
		Brackets: []BracketResult{br("baseline", f(26.2)), br("rom", f(42)), br("rom", f(42)), br("vram", f(60.25))}})
	rep, e := NewReport(test, "")
	if e != nil {
		t.Fatal(e)
	}
	if rep.PcbRun != "pcb_20260102T000000Z" || rep.Boots != 1 || len(rep.Rows) != 3 {
		t.Fatalf("the latest run must be used: %+v", rep)
	}
	rom := rep.Rows[1]
	if *rom.PcbMedian != 46 || *rom.Sim != 42 || *rom.WaitsAccess != 1 || rom.Verdict != "core differs" {
		t.Errorf("rom row %+v", rom)
	}
	if rep.Rows[0].WaitsAccess != nil || rep.Rows[0].Verdict != "match" || rep.Rows[2].Verdict != "match" {
		t.Errorf("baseline/vram rows %+v %+v", rep.Rows[0], rep.Rows[2])
	}
	md := rep.Markdown()
	for _, want := range []string{"### Test board (`fakeset`) - 20260102T000000Z\n",
		"Boots 1, 0 events, complete: true.",
		"| rom (read.w) | 0x100 | 50.00 / 44.00 / 46.00 | 42.00 | 1.00 | core differs |\n",
		"| baseline (none) | 0x100000 | 26.00 | 26.20 | - | match |\n"} {
		if !strings.Contains(md, want) {
			t.Errorf("markdown lacks %q:\n%s", want, md)
		}
	}
	rep, _ = NewReport(test, filepath.Join(dir, "pcb_20260101T000000Z"))
	if rep.Boots != 9 || rep.Rows[1].Verdict != "-" || !strings.Contains(rep.Markdown(), "| n/a | 42.00 | - | - |") {
		t.Errorf("an explicit run without brackets: %+v", rep.Rows[1])
	}
	if median([]float64{4, 1, 3, 2}) != 2.5 {
		t.Error("even-length median")
	}
}

func TestShow(t *testing.T) {
	test := fake_test(t)
	test.Watchdog = &Access{Access: "write.w", Addr: 0x300000, Why: "kick"}
	out := test.Show()
	for _, want := range []string{"fakeset (core fake): Test board\n", "  even lane: socket E1 (serves the markers)\n",
		"  odd lane: socket E2\n", "chip 27C512, 40-pin socket", "Work RAM 0x100000-0x103fff\n",
		"Watchdog: write.w 0x300000. kick\n", "  vram       write.w  0x200000"} {
		if !strings.Contains(out, want) {
			t.Errorf("show lacks %q:\n%s", want, out)
		}
	}
	if strings.Contains(out, "baseline") {
		t.Error("the baseline case is not listed")
	}
}
