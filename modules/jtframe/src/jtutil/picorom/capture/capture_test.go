package capture

import (
	"bytes"
	"jtutil/picorom"
	"testing"
	"time"
)

func TestWindow(t *testing.T) {
	u := picorom.Unit{Recorder: true, RomEnable: "1", AddrMask: "0x0000ffff"}
	opt := Options{Base: 0xfc00, Duration: time.Second, Send: "2"}
	img := bytes.Repeat([]byte{0xff}, 65536)
	if e := opt.validate(u, img); e != nil {
		t.Fatal(e)
	}
	for _, base := range []int{-1024, -1, 65536, 1} {
		invalid := opt
		invalid.Base = base
		if invalid.validate(u, img) == nil {
			t.Fatalf("invalid base %d", base)
		}
	}
	data := bytes.Clone(img)
	data[0xfc00] = 1
	if opt.validate(u, data) == nil || opt.verify(img, data) == nil {
		t.Fatal("accepted occupied window")
	}
	copy(data[0xfc00:], "PICO\x00")
	if e := opt.verify(img, data); e != nil {
		t.Fatal(e)
	}
	data[0xfc04] = 1
	if opt.verify(img, data) == nil {
		t.Fatal("accepted active window")
	}
	data[0xfc04] = 0
	data[0] = 0
	if opt.verify(img, data) == nil {
		t.Fatal("accepted unrelated image")
	}
}

func TestRecorderHistory(t *testing.T) {
	var res Result
	s := picorom.EventSnapshot{Session: true, Active: true}
	for i := range 64 {
		s.Count++
		s.Events = append(s.Events, picorom.Event{Sequence: i, Address: 256 + i})
		if len(s.Events) > 31 {
			s.Events = s.Events[1:]
		}
		if e := res.merge(s); e != nil {
			t.Fatal(e)
		}
	}
	if len(res.Events) != 64 || res.Events[42].Address != 298 {
		t.Fatal(res)
	}
	for _, bad := range []picorom.EventSnapshot{
		{}, {Session: true, Active: true, Count: 65, DroppedBytes: 1},
		{Session: true, Active: true, Count: 64, CaptureStopped: true},
		{Session: true, Active: true, Count: 67, Events: []picorom.Event{{Sequence: 66}}},
	} {
		if res.merge(bad) == nil {
			t.Fatal("accepted invalid snapshot", bad)
		}
	}
}
