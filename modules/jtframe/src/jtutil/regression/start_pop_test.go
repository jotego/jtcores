/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"context"
	"encoding/binary"
	"math"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestStartPeak(t *testing.T) {
	pcm := make([]byte, 4*(start_window+10))
	binary.LittleEndian.PutUint16(pcm[4*(start_window+5):], 0x7000) // after the window
	if p := start_peak(pcm); p != 0 {
		t.Errorf("a sample after the window counts: %d", p)
	}
	binary.LittleEndian.PutUint16(pcm[4*(start_window-1)+2:], uint16(0x8000)) // right channel, last sample
	if p := start_peak(pcm); p != 32768 {
		t.Errorf("peak %d, want 32768", p)
	}
	if p := start_peak(pcm[:8]); p != 0 {
		t.Errorf("short capture peak %d", p)
	}
}

func TestAudioStartPop(t *testing.T) {
	dir := t.TempDir()
	write := func(text string) string {
		path := filepath.Join(dir, audio_crc_name)
		if e := os.WriteFile(path, []byte(text), 0640); e != nil { t.Fatal(e) }
		return path
	}
	head := "# frames 100-2200: -23.0 LUFS, 27% audible, peak -1.9 dBFS\n"
	if db, ok := audio_start_pop(write(head + "# start-up peak 23971 in the first 100 ms\n1 3145 6dc7d38c\n")); !ok || math.Abs(db+2.7) > 0.05 {
		t.Errorf("sf-like pop: %.2f %v", db, ok)
	}
	if _, ok := audio_start_pop(write(head + "# start-up peak 32 in the first 100 ms\n")); ok {
		t.Error("a -60 dBFS start is a pop")
	}
	if _, ok := audio_start_pop(write(head + "# frame samples crc32\n1 3145 6dc7d38c\n")); ok {
		t.Error("a file without the line has a pop")
	}
}

func TestReduceAudioStartPeak(t *testing.T) {
	need_ffmpeg(t)
	for _, c := range []struct {
		level int16
		pop   bool
	}{{0, false}, {100, true}} {
		dir := t.TempDir()
		if e := fake_audio(dir, 30, c.level); e != nil { t.Fatal(e) }
		if _, e := reduce_audio(context.Background(), dir, 1, 30); e != nil { t.Fatal(e) }
		data, _ := os.ReadFile(filepath.Join(dir, audio_crc_name))
		if !strings.Contains(string(data), "\n# start-up peak ") {
			t.Errorf("level %d: no start-up line in %q", c.level, data[:100])
		}
		if _, ok := audio_start_pop(filepath.Join(dir, audio_crc_name)); ok != c.pop {
			t.Errorf("level %d: pop %v, want %v", c.level, ok, c.pop)
		}
		if _, e := read_audio_crc(filepath.Join(dir, audio_crc_name)); e != nil {
			t.Error(e)
		}
	}
}

func TestFormatStartPops(t *testing.T) {
	var b strings.Builder
	format_start_pops(&b, []GameResult{{Core: "sf", Setname: "sf", Outcome: Pass}})
	if b.Len() != 0 {
		t.Errorf("section without pops: %q", b.String())
	}
	pop, other := -2.7, -12.5
	format_start_pops(&b, []GameResult{{Core: "sf", Setname: "sf", StartPop: &pop}, {Core: "kiwi", Setname: "kageki", StartPop: &other}, {Core: "cps1", Setname: "sf2"}})
	got := b.String()
	if !strings.Contains(got, "## Start-up pops") || !strings.Contains(got, "2 games") ||
		!strings.Contains(got, "| `sf/sf` | -2.7 |") || strings.Index(got, "kiwi/kageki") > strings.Index(got, "sf/sf") || strings.Contains(got, "sf2") {
		t.Errorf("section:\n%s", got)
	}
}
