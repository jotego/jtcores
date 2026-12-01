/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"context"
	"encoding/binary"
	"fmt"
	"hash/crc32"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// fake_audio writes Main's audio files: 2 samples of frame 0, then frames
// 1..last+1 of 3 or 4 samples. Sample n of the capture is {level+n, -n}
func fake_audio(dir string, last uint64, level int16) error {
	var pcm []byte
	var idx strings.Builder
	n := 0
	for f := uint64(0); f <= last+1; f++ {
		count := 3 + int(f%2)
		if f == 0 {
			count = 2
		}
		fmt.Fprintf(&idx, "%d %d\n", f, n)
		for i := 0; i < count; i++ {
			pcm = binary.LittleEndian.AppendUint16(pcm, uint16(level+int16(n)))
			pcm = binary.LittleEndian.AppendUint16(pcm, uint16(-int16(n)))
			n++
		}
	}
	fmt.Fprintf(&idx, "end %d 262154\n", n)
	if e := os.WriteFile(filepath.Join(dir, "audio.pcm"), pcm, 0640); e != nil { return e }
	return os.WriteFile(filepath.Join(dir, "audio.idx"), []byte(idx.String()), 0640)
}

func need_ffmpeg(t *testing.T) {
	if _, e := exec.LookPath("ffmpeg"); e != nil {
		t.Skip("no ffmpeg")
	}
}

func TestReduceAudio(t *testing.T) {
	need_ffmpeg(t)
	dir := t.TempDir()
	if e := fake_audio(dir, 5, 100); e != nil { t.Fatal(e) }
	pcm, _ := os.ReadFile(filepath.Join(dir, "audio.pcm"))
	if e := reduce_audio(context.Background(), dir, 5); e != nil { t.Fatal(e) }
	frames, e := read_audio_crc(filepath.Join(dir, audio_crc_name)); if e != nil { t.Fatal(e) }
	if len(frames) != 5 {
		t.Fatalf("%d frames", len(frames))
	}
	start := 2
	for f := uint64(1); f <= 5; f++ {
		count := 3 + int(f%2)
		want := audio_frame{f, count, crc32.ChecksumIEEE(pcm[4*start : 4*(start+count)])}
		if frames[f] != want {
			t.Errorf("frame %d: %+v, want %+v", f, frames[f], want)
		}
		start += count
	}
	for _, name := range []string{"audio.pcm", "audio.idx"} {
		if _, e := os.Stat(filepath.Join(dir, name)); !os.IsNotExist(e) {
			t.Errorf("%s left", name)
		}
	}
	flac, e := os.ReadFile(filepath.Join(dir, "audio.flac"))
	if e != nil || !strings.HasPrefix(string(flac), "fLaC") {
		t.Errorf("audio.flac: %v", e)
	}
	if e = reduce_audio(context.Background(), t.TempDir(), 5); e != nil {
		t.Errorf("a folder without audio: %v", e)
	}
	silent := t.TempDir()
	os.WriteFile(filepath.Join(silent, "audio.idx"), []byte("end 0 0\n"), 0640)
	os.WriteFile(filepath.Join(silent, "audio.pcm"), nil, 0640)
	if e = reduce_audio(context.Background(), silent, 5); e != nil {
		t.Errorf("no samples: %v", e)
	}
	if left, _ := filepath.Glob(filepath.Join(silent, "*")); len(left) != 0 {
		t.Errorf("no samples left %v", left)
	}
}

func TestReduceAudioErrors(t *testing.T) {
	cases := map[string]string{
		"0 0\n1 2\n2 4\nend 8 1\n":        "lacks frame 3",
		"0 0\n1 2\n2 4\n3 6\nend 8 1\n":   "lacks frame 4",
		"0 0\n1 2\n2 4\n3 6\nend 9 1\n":   "has 32 bytes",
		"0 0\n1 2\n3 4\n4 6\nend 8 1\n":   "lacks frame 2",
		"0 0\n2 2\n1 4\nend 8 1\n":        "line 3",
		"0 0\n1 2\n2 4\n3 6\n":            "no end line",
		"0 0\n1 2\n2 4\nend 8 1\n3 6\n":   "after the end line",
	}
	for idx, want := range cases {
		dir := t.TempDir()
		os.WriteFile(filepath.Join(dir, "audio.idx"), []byte(idx), 0640)
		os.WriteFile(filepath.Join(dir, "audio.pcm"), make([]byte, 32), 0640)
		e := reduce_audio(context.Background(), dir, 3)
		if e == nil || !strings.Contains(e.Error(), want) {
			t.Errorf("%q: %v, want %q", idx, e, want)
		}
	}
}

func TestAudioVerdict(t *testing.T) {
	dir := t.TempDir()
	write := func(name, text string) string {
		p := filepath.Join(dir, name)
		os.WriteFile(p, []byte("# header\n"+text), 0640)
		return p
	}
	ref := write("ref", "1 3 00000001\n2 4 00000002\n3 3 00000003\n")
	same := write("same", "1 3 00000009\n2 4 00000002\n3 3 00000003\n")
	longer := write("longer", "1 3 00000001\n2 5 00000002\n3 3 00000004\n")
	none := filepath.Join(dir, "none")
	for _, c := range []struct {
		ref, got string
		msg      string
		is_new   bool
	}{
		{ref, same, "", false}, // frame 1 is before the compared range
		{ref, longer, "audio 2/2 frames differ", false},
		{none, same, "audio has no reference", true},
		{ref, none, "no audio, ref has audio", false},
		{none, none, "", false},
	} {
		msg, is_new, e := audio_verdict(c.ref, c.got, 2, 3)
		if e != nil || msg != c.msg || is_new != c.is_new {
			t.Errorf("%s vs %s: %q %v %v", c.ref, c.got, msg, is_new, e)
		}
	}
	if _, _, e := audio_verdict(ref, write("short", "2 4 00000002\n"), 2, 3); e == nil {
		t.Error("a capture without frame 3 compared")
	}
}

// a1 records audio, a2 and b1 do not
func TestRunAudio(t *testing.T) {
	need_ffmpeg(t)
	lab := new_lab()
	lab.audio["a1"] = 10
	opts, out := fake_run(t, lab, "m1")
	p := run_games(t, opts, out)
	check_results(t, p, map[string]Outcome{"aaa/a1": New, "aaa/a2": New, "bbb/b1": New})
	a1 := filepath.Join(opts.Root, "aaa", "a1")
	files, _ := filepath.Glob(filepath.Join(a1, "new", "*"))
	var names []string
	for _, f := range files {
		names = append(names, filepath.Base(f))
	}
	if strings.Join(names, " ") != "audio.crc audio.flac frame_00000100.png frame_00000200.png" {
		t.Errorf("new files %v", names)
	}
	for _, set := range []string{"aaa/a1", "aaa/a2", "bbb/b1"} {
		game := filepath.Join(opts.Root, set)
		os.Rename(filepath.Join(game, "new"), filepath.Join(game, "ref"))
	}
	again := func(want Outcome, msg string) {
		t.Helper()
		os.Remove(filepath.Join(opts.Root, "log", p.Commit[:7]+".json"))
		p = run_games(t, opts, out)
		check_results(t, p, map[string]Outcome{"aaa/a1": want, "aaa/a2": Pass, "bbb/b1": Pass})
		if p.Games["aaa/a1"].Message != msg {
			t.Errorf("a1 message %q, want %q", p.Games["aaa/a1"].Message, msg)
		}
	}
	again(Pass, "")
	lab.audio["a1"] = 11
	again(Fail, "0/2 frames differ, audio 151/151 frames differ")
	os.RemoveAll(filepath.Join(a1, "fail"))
	os.Remove(filepath.Join(a1, "ref", audio_crc_name))
	os.Remove(filepath.Join(a1, "ref", "audio.flac"))
	again(Pass, "audio adopted")
	if _, e := os.Stat(filepath.Join(a1, "ref", audio_crc_name)); e != nil {
		t.Error("audio not adopted into ref")
	}
	log, _ := os.ReadFile(filepath.Join(a1, "log"))
	rows := strings.Split(strings.TrimSpace(string(log)), "\n")
	if len(rows) < 2 || !strings.Contains(rows[len(rows)-2], " AUDIO ") || !strings.Contains(rows[len(rows)-1], " PASS ") {
		t.Errorf("a1 log %q", log)
	}
	if _, e := os.Stat(filepath.Join(a1, "new")); !os.IsNotExist(e) {
		t.Error("new folder after adopting audio")
	}
	again(Pass, "")
	delete(lab.audio, "a1")
	again(Fail, "0/2 frames differ, no audio, ref has audio")
}
