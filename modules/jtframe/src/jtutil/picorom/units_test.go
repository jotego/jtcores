/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 6-12-2026 */

package picorom

import (
	"bytes"
	"context"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// fake_sysfs points ListUsb to a temporary sysfs tree. Each device is
// "vendor:product:serial"
func fake_sysfs(t *testing.T, devs ...string) {
	dir := t.TempDir()
	for k, d := range devs {
		f := strings.SplitN(d, ":", 3)
		sub := filepath.Join(dir, fmt.Sprintf("1-%d", k+1))
		os.Mkdir(sub, 0o775)
		for name, v := range map[string]string{"idVendor": f[0], "idProduct": f[1], "serial": f[2],
			"busnum": "3", "devnum": fmt.Sprint(10 + k)} {
			os.WriteFile(filepath.Join(sub, name), []byte(v+"\n"), 0o664)
		}
	}
	old := sysfs_usb
	sysfs_usb = dir
	t.Cleanup(func() { sysfs_usb = old })
}

func TestListUsb(t *testing.T) {
	fake_sysfs(t, "2e8a:000a:AAAA0001:alpha", "1d6b:0002:0000", "2e8a:000a:BBBB0002:beta")
	devs, e := ListUsb()
	if e != nil || len(devs) != 2 {
		t.Fatalf("%v %+v", e, devs)
	}
	if devs[0] != (UsbDevice{Serial: "AAAA0001", Name: "alpha", Bus: 3, Dev: 10}) || devs[1].Name != "beta" {
		t.Errorf("parsed %+v", devs)
	}
	_, e = FindUnit(&Lab{}, "gamma")
	if e == nil || !strings.Contains(e.Error(), "Found: alpha, beta") {
		t.Errorf("an absent unit must list the connected ones: %v", e)
	}
	sysfs_usb = filepath.Join(t.TempDir(), "none")
	if _, e := ListUsb(); e == nil {
		t.Error("a missing sysfs folder must fail")
	}
}

func TestNoUnits(t *testing.T) {
	fake_sysfs(t)
	units, e := Units(&Lab{})
	if e != nil || units == nil || len(units) != 0 {
		t.Errorf("no units must give an empty list: %v %v", units, e)
	}
	_, e = FindUnit(&Lab{}, "alpha")
	if e == nil || !strings.Contains(e.Error(), "no PicoROM found") {
		t.Errorf("FindUnit: %v", e)
	}
	_, e = Probe(context.Background(), &Lab{}, &manual_power{}, "alpha", time.Second, time.Millisecond)
	if e == nil || !strings.Contains(e.Error(), "not connected") {
		t.Errorf("Probe must fail before touching power: %v", e)
	}
	dir := t.TempDir()
	img := filepath.Join(dir, "a.bin")
	os.WriteFile(img, []byte{1, 2, 3}, 0o664)
	rep, e := LoadImages(&Lab{}, []LoadJob{{Name: "alpha", Path: img}}, "64k", filepath.Join(dir, "out"), false)
	if e == nil || !strings.HasPrefix(e.Error(), "alpha: ") || rep == nil || len(rep.Units) != 0 {
		t.Errorf("loading into an absent unit: %v", e)
	}
	if _, e := os.Stat(filepath.Join(dir, "out", "report.json")); e == nil {
		t.Error("a failed load must not write report.json")
	}
}

func TestUsable(t *testing.T) {
	if (Unit{}).Usable() != nil {
		t.Error("a unit unknown to the lab is usable")
	}
	if (Unit{Lab: &LabUnit{Name: "a", Note: "spare"}}).Usable() != nil {
		t.Error("a lab unit without a disabled reason is usable")
	}
}

func TestLoadArgs(t *testing.T) {
	dir := t.TempDir()
	if _, e := LoadImages(&Lab{}, nil, "48k", dir, false); e == nil || !strings.Contains(e.Error(), "128k, 256k, 64k") {
		t.Errorf("unknown size must list the sizes: %v", e)
	}
	jobs := []LoadJob{{Name: "a"}, {Name: "b"}}
	if _, e := LoadImages(&Lab{}, jobs, "64k", dir, true); e == nil || !strings.Contains(e.Error(), "one unit") {
		t.Errorf("XGecu with two units: %v", e)
	}
	if _, e := MiniproRead("", filepath.Join(dir, "x.bin")); e == nil || !strings.Contains(e.Error(), "minipro_device") {
		t.Errorf("minipro without a device: %v", e)
	}
	if Sha(nil) != "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" {
		t.Error("sha256 of nothing")
	}
}

func TestPrepareLimits(t *testing.T) {
	full := bytes.Repeat([]byte{0}, rom_capacity)
	if got, e := PrepareImage(full, "256k"); e != nil || len(got) != rom_capacity {
		t.Errorf("a full 256k image: %v", e)
	}
	if _, e := PrepareImage(append(full, 0xFF), "256k"); e == nil || !strings.Contains(e.Error(), "holds") {
		t.Errorf("an image above the PicoROM capacity: %v", e)
	}
	img := bytes.Repeat([]byte{0xFF}, 0x30000)
	img[0x2ffff] = 0
	if _, e := PrepareImage(img, "128k"); e == nil || !strings.Contains(e.Error(), "0x2ffff") {
		t.Errorf("data above the window must name its offset: %v", e)
	}
}

func TestProbeSummary(t *testing.T) {
	sample := func(states ...string) *ProbeResult {
		r := &ProbeResult{}
		for _, s := range states {
			r.Samples = append(r.Samples, ProbeSample{State: s})
		}
		r.summarize()
		return r
	}
	if r := sample("garbage"); r.Verdict != "no samples" || r.Pins != 0 {
		t.Errorf("undecodable samples: %+v", r)
	}
	// CE and OE high (bits 21, 20): not selected
	if r := sample("0030fff8,ff,1,0030fff8", "0030fff8,ff,1,0030fff8"); !strings.Contains(r.Verdict, "stuck") ||
		r.Pins != 4 || r.Distinct != 1 || r.Top[0] != (ProbeCount{"0x0fff8", 4}) {
		t.Errorf("stuck bus: %+v", r)
	}
	if r := sample("00300001,ff,1,00300002"); !strings.Contains(r.Verdict, "never selected") {
		t.Errorf("moving unselected bus: %s", r.Verdict)
	}
	r := sample("00000010,4e,0,00300011", "00000010,4e,0,00000012")
	if r.Verdict != "the socket is being read" || r.Selected != 3 || r.TopRead[0] != (ProbeCount{"0x00010", 2}) {
		t.Errorf("selected reads: %+v", r)
	}
	m := map[int]int{}
	for k := range 12 {
		m[k] = k
	}
	tp := top(m)
	if len(tp) != 8 || tp[0].Count != 11 || tp[7].Count != 4 {
		t.Errorf("top keeps the 8 largest counts: %+v", tp)
	}
}
