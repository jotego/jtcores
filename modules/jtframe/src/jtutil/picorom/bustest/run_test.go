/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 6-12-2026 */

package bustest

import (
	"strings"
	"testing"

	"jtutil/picorom"
)

// fake_test builds a two-lane m68k test in a temporary JTROOT/CORES tree,
// without reading any core configuration
func fake_test(t *testing.T) *Test {
	root := t.TempDir()
	t.Setenv("JTROOT", root)
	t.Setenv("CORES", root+"/cores")
	s := &Spec{Core: "fake", Set: "fakeset", Board: "Test board", Cpu: "m68k", CpuHz: 16000000,
		Rom:       Rom{Even: "E1", Odd: "E2", Pins: 40, Chip: "27C512"},
		Ram:       Ram{Base: 0x100000, Size: 0x4000},
		Cases:     []Access{{Name: "rom", Addr: 0x100, Access: "read.w"}, {Name: "vram", Addr: 0x200000, Access: "write.w"}},
		Checklist: []string{"remove the battery"}}
	if e := s.validate(); e != nil {
		t.Fatal(e)
	}
	test, e := NewTest(s)
	if e != nil {
		t.Fatal(e)
	}
	return test
}

type fake_power struct{ on *bool }

func (p fake_power) Status() (picorom.PowerState, error) { return picorom.PowerState{On: p.on}, nil }
func (p fake_power) Set(on bool) (picorom.PowerState, error) {
	return picorom.PowerState{On: &on}, nil
}
func (p fake_power) Describe() string { return "test switch" }

func fake_unit(name string, recorder bool, disabled string) picorom.Unit {
	u := picorom.Unit{UsbDevice: picorom.UsbDevice{Name: name, Serial: "S-" + name}, Recorder: recorder}
	if disabled != "" {
		u.Lab = &picorom.LabUnit{Name: name, Disabled: disabled}
	}
	return u
}

func TestPick(t *testing.T) {
	r := &Runner{t: fake_test(t)}
	units := []picorom.Unit{fake_unit("rec", true, ""), fake_unit("bad", false, "shorted"),
		fake_unit("plain", false, ""), fake_unit("rec2", true, "")}
	used := map[string]bool{}
	pick := func(lane string, comms bool) string {
		u, e := r.pick(units, used, lane, comms)
		if e != nil {
			t.Fatalf("%s: %v", lane, e)
		}
		used[u.Name] = true
		return u.Name
	}
	if n := pick("even", true); n != "rec" {
		t.Errorf("comms lane got %s", n)
	}
	if n := pick("odd", false); n != "plain" {
		t.Errorf("other lanes prefer units without the recorder, got %s", n)
	}
	if n := pick("odd", false); n != "rec2" {
		t.Errorf("a recorder unit is the fallback, got %s", n)
	}
	_, e := r.pick(units, used, "odd", false)
	if e == nil || !strings.Contains(e.Error(), "bad (disabled)") || !strings.Contains(e.Error(), "rec (recorder)") {
		t.Errorf("no unit left: %v", e)
	}
	_, e = r.pick(units, map[string]bool{"rec": true, "rec2": true}, "even", true)
	if e == nil || !strings.Contains(e.Error(), "with the event recorder") {
		t.Errorf("comms lane without a recorder: %v", e)
	}
	r.opt.Units = map[string]string{"odd": "bad", "even": "gone"}
	if u, _ := r.pick(units, nil, "odd", false); u.Name != "bad" {
		t.Errorf("an override is returned as given (place checks Usable), got %s", u.Name)
	}
	if _, e := r.pick(units, nil, "even", true); e == nil || !strings.Contains(e.Error(), `"gone"`) {
		t.Errorf("override for an absent unit: %v", e)
	}
}

func TestPlanAndPower(t *testing.T) {
	on, off := true, false
	r := &Runner{t: fake_test(t), power: fake_power{on: &on}}
	if _, e := r.require_off(); e == nil || !strings.Contains(e.Error(), "test switch") {
		t.Errorf("powered PCB: %v", e)
	}
	r.power = fake_power{on: &off}
	if _, e := r.require_off(); e != nil {
		t.Error(e)
	}
	r.power = fake_power{}
	if _, e := r.require_off(); e != nil {
		t.Errorf("unknown power state is left to the caller: %v", e)
	}
	u := fake_unit("rec", true, "")
	u.Lab = &picorom.LabUnit{Pins: 32}
	r.res.Placement = []Placement{{Lane: "even", Socket: "E1", Unit: u, Comms: true},
		{Lane: "odd", Socket: "E2", Unit: fake_unit("plain", false, "")}}
	plan := r.plan()
	for _, want := range []string{
		"fakeset: Test board\n",
		"Core fake, m68k at 16.000 MHz, 3 cases\n",
		"Power: test switch\n",
		"  even   socket E1     <- rec (S-rec, records markers)\n",
		"socket is 40-pin and the unit 32-pin",
		"  odd    socket E2     <- plain (S-plain)\n",
		"  - remove the battery\n"} {
		if !strings.Contains(plan, want) {
			t.Errorf("plan lacks %q:\n%s", want, plan)
		}
	}
	if strings.Count(plan, "adapter") != 1 {
		t.Error("only the 32-pin unit needs an adapter")
	}
}

// Events arriving out of order with a sequence gap: the run is incomplete
func TestComputeGaps(t *testing.T) {
	r := &Runner{t: fake_test(t)}
	ev := func(seq, addr int, us uint32) picorom.Event {
		return picorom.Event{Sequence: seq, Address: addr, TimeUs: us}
	}
	r.res.Events = []picorom.Event{ev(0, MarkStart, 0), ev(1, MarkCase0, 0xFFFFFF00), ev(3, MarkCase0+1, 0x100),
		ev(4, MarkEnd, 0x200)}
	r.compute()
	if len(r.res.Gaps) != 1 || r.res.Gaps[0] != 3 || r.res.Complete {
		t.Errorf("gaps %v complete %v", r.res.Gaps, r.res.Complete)
	}
	b := r.res.Brackets[0]
	if b.DurationUs == nil || *b.DurationUs != 0x200 {
		t.Errorf("the microsecond counter wraps modulo 2^32: %v", b.DurationUs)
	}
	if len(r.res.Brackets) != len(r.t.Brackets) || r.res.Brackets[1].Cycles != nil {
		t.Error("brackets without markers have no cycles")
	}
}
