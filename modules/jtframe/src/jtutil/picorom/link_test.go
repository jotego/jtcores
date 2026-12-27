/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 6-12-2026 */

package picorom

import (
	"bytes"
	"encoding/binary"
	"errors"
	"strings"
	"testing"
)

// fake_pico answers the packet protocol from an in-memory image and
// parameter table. Packets in queue are delivered before any reply.
type fake_pico struct {
	mem    []byte
	params map[string]string
	queue  [][]byte
	sent   [][]byte
	reads  int
	hook   func(f *fake_pico, kind byte, payload []byte) bool // true: handled
}

func new_fake() *fake_pico {
	return &fake_pico{mem: make([]byte, 0x10000), params: map[string]string{"status": "ok"}}
}

func fake_pkt(kind byte, payload []byte) []byte {
	return append([]byte{kind, byte(len(payload))}, payload...)
}

func (f *fake_pico) reply(kind byte, payload []byte) {
	f.queue = append(f.queue, fake_pkt(kind, payload))
}

func (f *fake_pico) close() {}

func (f *fake_pico) bulk(ep uint32, buf []byte, timeout_ms int) (int, error) {
	if ep == ep_in {
		if len(f.queue) == 0 {
			return 0, ErrTimeout
		}
		n := copy(buf, f.queue[0])
		f.queue = f.queue[1:]
		return n, nil
	}
	f.sent = append(f.sent, append([]byte{}, buf...))
	kind, payload := buf[0], buf[2:]
	if f.hook != nil && f.hook(f, kind, payload) {
		return len(buf), nil
	}
	switch kind {
	case pkt_get_param:
		name := strings.TrimSuffix(string(payload), "\x00")
		if v, ok := f.params[name]; ok {
			f.reply(pkt_param, []byte(v))
		} else {
			f.reply(pkt_param_error, nil)
		}
	case pkt_set_param:
		name, v, _ := strings.Cut(strings.TrimSuffix(string(payload), "\x00"), ",")
		f.params[name] = v
		f.reply(pkt_param, []byte(v))
	case pkt_read:
		f.reads++
		pos, n := binary.LittleEndian.Uint32(payload), int(payload[4])
		f.reply(pkt_read_data, append(append([]byte{}, payload[:4]...), f.mem[pos:int(pos)+n]...))
	case pkt_write:
		copy(f.mem[binary.LittleEndian.Uint32(payload):], payload[4:])
	case pkt_comms_start, pkt_comms_end:
		f.reply(pkt_debug, nil)
	}
	return len(buf), nil
}

func TestLinkParams(t *testing.T) {
	f := new_fake()
	f.params["name"] = "unit"
	l := &Link{usb: f}
	if v, e := l.Get("name"); e != nil || v != "unit" {
		t.Errorf("Get: %q %v", v, e)
	}
	if !bytes.Equal(f.sent[0], fake_pkt(pkt_get_param, []byte("name\x00"))) {
		t.Errorf("get_param framing %x", f.sent[0])
	}
	if v, e := l.Set("addr_mask", "0xffff"); e != nil || v != "0xffff" {
		t.Errorf("Set: %q %v", v, e)
	}
	if _, e := l.Get("bus_state"); !errors.Is(e, ErrParam) || !strings.Contains(e.Error(), "bus_state") {
		t.Errorf("a missing parameter must give ErrParam naming it: %v", e)
	}
	if _, e := l.Set(strings.Repeat("x", 30), "0123456789"); e == nil {
		t.Error("a payload above 36 bytes was sent")
	}
	f.reply(pkt_error, []byte("bad"))
	if _, _, e := l.receive(10); e == nil || !strings.Contains(e.Error(), "firmware error") {
		t.Errorf("firmware error packet: %v", e)
	}
	f.queue = append(f.queue, []byte{pkt_param, 5, 'a'}) // length byte lies
	if _, _, e := l.receive(10); e == nil || !strings.Contains(e.Error(), "malformed") {
		t.Errorf("malformed packet: %v", e)
	}
	f.reply(pkt_read_data, nil)
	if _, e := l.expect(pkt_param); e == nil || !strings.Contains(e.Error(), "expected packet") {
		t.Errorf("unexpected packet kind: %v", e)
	}
	for range 40 {
		f.reply(pkt_debug, nil)
	}
	if _, e := l.expect(pkt_param); e == nil || !strings.Contains(e.Error(), "unsolicited") {
		t.Errorf("endless debug packets: %v", e)
	}
	f.queue = nil
	l.drain() // must return on timeout
}

func TestLinkReadWrite(t *testing.T) {
	f := new_fake()
	l := &Link{usb: f}
	data := make([]byte, 100)
	for k := range data {
		data[k] = byte(k * 7)
	}
	if e := l.Write(0x123, data); e != nil {
		t.Fatal(e)
	}
	// 4 write packets of up to 32 bytes, then the status fence
	if len(f.sent) != 5 || f.sent[0][0] != pkt_write || f.sent[0][1] != 36 || f.sent[3][1] != 8 {
		t.Fatalf("write framing: %d packets, first %x", len(f.sent), f.sent[0][:6])
	}
	if binary.LittleEndian.Uint32(f.sent[1][2:]) != 0x123+32 || f.sent[4][0] != pkt_get_param {
		t.Errorf("second chunk offset or missing fence")
	}
	back, e := l.Read(0x123, len(data))
	if e != nil || !bytes.Equal(back, data) || f.reads != 4 {
		t.Errorf("readback: %v, %d reads", e, f.reads)
	}
	// stale or debug packets in between are tolerated, comms data is kept
	f.reply(pkt_debug, []byte("log"))
	f.reply(pkt_comms_data, []byte("hi"))
	if _, e := l.Read(0, 4); e != nil || string(l.received) != "hi" {
		t.Errorf("interleaved packets: %v %q", e, l.received)
	}
	f.hook = func(f *fake_pico, kind byte, p []byte) bool {
		if kind != pkt_read {
			return false
		}
		f.reply(pkt_read_data, append(binary.LittleEndian.AppendUint32(nil, 0x999), make([]byte, p[4])...))
		return true
	}
	if _, e := l.Read(0, 4); e == nil || !strings.Contains(e.Error(), "mismatch") {
		t.Errorf("wrong readback offset accepted: %v", e)
	}
}

func TestLinkComms(t *testing.T) {
	f := new_fake()
	l := &Link{usb: f}
	if e := l.CommsStart(0x100); e == nil {
		t.Error("unaligned comms base accepted")
	}
	if e := l.CommsStart(0xDC00); e != nil {
		t.Fatal(e)
	}
	if !bytes.Equal(f.sent[0], fake_pkt(pkt_comms_start, []byte{0, 0xdc, 0, 0})) {
		t.Errorf("comms start framing %x", f.sent[0])
	}
	f.hook = func(f *fake_pico, kind byte, p []byte) bool {
		switch {
		case kind == pkt_comms_data && len(p) == 0: // poll: CPU bytes arrive
			f.reply(pkt_comms_data, []byte("AB"))
			return true
		case kind == pkt_comms_end:
			f.reply(pkt_param, nil)
			return true
		}
		return false
	}
	if e := l.Send([]byte("A")); e != nil {
		t.Fatal(e)
	}
	got, e := l.Poll()
	if e != nil || string(got) != "AB" {
		t.Errorf("poll: %q %v", got, e)
	}
	if got, _ = l.Poll(); string(got) != "AB" || string(l.received) != "ABAB" {
		t.Errorf("second poll returns only new bytes: %q", got)
	}
	if e := l.CommsEnd(); e == nil || !strings.Contains(e.Error(), "comms end") {
		t.Errorf("non-debug acknowledge accepted: %v", e)
	}
}

func put32(b []byte, at int, v uint32) { binary.LittleEndian.PutUint32(b[at:], v) }

func TestLinkEvents(t *testing.T) {
	f := new_fake()
	l := &Link{usb: f}
	base := 0xDC00
	s, e := l.Events(base)
	if e != nil || s.Session {
		t.Fatalf("no header must give no session: %+v %v", s, e)
	}
	win := f.mem[base:]
	copy(win, "PICO")
	put32(win, 4, 1)
	put32(win, 32, 33) // ring wrapped: events 2..32 remain
	put32(win, 36, 5)
	put32(win, 40, 777)
	for i := range 33 {
		at := 0x104 + (i%event_ring_entries)*8
		put32(win, at, uint32(0x100+i))
		put32(win, at+4, uint32(10*i))
	}
	s, e = l.Events(base)
	if e != nil || !s.Session || !s.Active || s.CaptureStopped || s.DroppedBytes != 5 || s.LastEventUs != 777 {
		t.Fatalf("snapshot %+v %v", s, e)
	}
	if len(s.Events) != event_ring_entries || s.Events[0].Sequence != 2 || s.Events[0].Address != 0x102 ||
		s.Events[30].Sequence != 32 || s.Events[30].TimeUs != 320 {
		t.Errorf("ring order: first %+v last %+v", s.Events[0], s.Events[len(s.Events)-1])
	}
	// the count keeps moving between the two reads: no stable snapshot
	n := uint32(0)
	f.hook = func(f *fake_pico, kind byte, p []byte) bool {
		if kind == pkt_read {
			n++
			put32(f.mem[base:], 32, n)
		}
		return false
	}
	if _, e := l.Events(base); e == nil || !strings.Contains(e.Error(), "stable") {
		t.Errorf("moving count: %v", e)
	}
}
