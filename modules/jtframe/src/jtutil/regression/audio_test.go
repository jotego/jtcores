/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"encoding/binary"
	"fmt"
	"hash/crc32"
	"image"
	"image/color"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

// fake_count is the number of samples of frame f in fake_audio
func fake_count(f uint64) int {
	if f == 0 {
		return 2
	}
	return audio_rate/60 + int(f%2)
}

// fake_audio writes Main's audio files: frames 0..last+1 of fake_count samples.
// Sample n of the capture is {level+n, -n}, a loud sawtooth. Level 0 is silence
func fake_audio(dir string, last uint64, level int16) error {
	var pcm []byte
	var idx strings.Builder
	n := 0
	for f := uint64(0); f <= last+1; f++ {
		fmt.Fprintf(&idx, "%d %d\n", f, n)
		for i := 0; i < fake_count(f); i++ {
			l, r := level+int16(n), -int16(n)
			if level == 0 {
				l, r = 0, 0
			}
			pcm = binary.LittleEndian.AppendUint16(pcm, uint16(l))
			pcm = binary.LittleEndian.AppendUint16(pcm, uint16(r))
			n++
		}
	}
	fmt.Fprintf(&idx, "end %d 262154\n", n)
	if e := os.WriteFile(filepath.Join(dir, "audio.pcm"), pcm, 0640); e != nil {
		return e
	}
	return os.WriteFile(filepath.Join(dir, "audio.idx"), []byte(idx.String()), 0640)
}

func need_ffmpeg(t *testing.T) {
	if _, e := exec.LookPath("ffmpeg"); e != nil {
		t.Skip("no ffmpeg")
	}
}

func TestMixerPeakCount(t *testing.T) {
	need_ffmpeg(t)
	lab := new_lab()
	lab.audio["a1"] = 10
	lab.peaks = map[string]uint32{"a1": 65539}
	opts, out := fake_run(t, lab, "m1")
	p := run_games(t, opts, out)
	game := filepath.Join(opts.Root, "aaa", "a1")
	got := p.Games["aaa/a1"].SndPeak
	if got == nil || *got != 65539 || p.Games["aaa/a2"].SndPeak != nil {
		t.Fatalf("peak count: %+v", p.Games)
	}
	if _, err := os.Stat(filepath.Join(game, "new", "audio.peak")); !os.IsNotExist(err) {
		t.Error("audio.peak left in capture")
	}
	rows := review_levels(game, "new")
	if len(rows) != 1 || rows[0].SndPeak != "341.3 ms" || !rows[0].Clipped {
		t.Fatalf("peak review: %+v", rows)
	}
	if err := os.Rename(filepath.Join(game, "new"), filepath.Join(game, "ref")); err != nil {
		t.Fatal(err)
	}
	lab.peaks["a1"] = 0
	if err := os.Remove(filepath.Join(opts.Root, "log", p.Commit[:7]+".json")); err != nil {
		t.Fatal(err)
	}
	p = run_games(t, opts, out)
	g := p.Games["aaa/a1"]
	if g.Result != Pass || g.SndPeak == nil || *g.SndPeak != 0 {
		t.Fatalf("same PCM, no clips: %+v", g)
	}
	quiet := &game_audio{LUFS: -33, Peak: -12, GameVol: 128}
	games := []GameResult{{Core: "aaa", Setname: "a1", Audio: quiet, SndPeak: got}, {Core: "aaa", Setname: "a2", Audio: quiet, SndPeak: g.SndPeak}, {Core: "aaa", Setname: "a3"}}
	report := format_github_summary(Summary{Games: games}, "")
	if !strings.Contains(report, "1 of 2 measured games") || !strings.Contains(report, "| `aaa/a1` | 65539 |") || strings.Contains(report, "setname=\"a1\"") || !strings.Contains(report, "setname=\"a2\"") {
		t.Fatal(report)
	}
}

func TestInvalidMixerPeakCount(t *testing.T) {
	for _, raw := range []string{"", "-1", "3 4", "4294967296", "3202"} {
		dir := t.TempDir()
		if err := fake_audio(dir, 1, 1); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, "audio.peak"), []byte(raw), 0640); err != nil {
			t.Fatal(err)
		}
		if _, err := reduce_audio(t.Context(), dir, 1, 1); err == nil || !strings.Contains(err.Error(), "audio.peak") {
			t.Errorf("%q: %v", raw, err)
		}
	}
}

func TestReduceAudio(t *testing.T) {
	need_ffmpeg(t)
	dir := t.TempDir()
	if e := fake_audio(dir, 30, 100); e != nil {
		t.Fatal(e)
	}
	pcm, _ := os.ReadFile(filepath.Join(dir, "audio.pcm"))
	if note, e := reduce_audio(t.Context(), dir, 1, 30); e != nil || note != "" {
		t.Fatal(note, e)
	}
	frames, e := read_audio_crc(filepath.Join(dir, audio_crc_name))
	if e != nil {
		t.Fatal(e)
	}
	if len(frames) != 30 {
		t.Fatalf("%d frames", len(frames))
	}
	start := 2
	for f := uint64(1); f <= 30; f++ {
		count := fake_count(f)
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
	if _, e = reduce_audio(t.Context(), t.TempDir(), 1, 5); e != nil {
		t.Errorf("a folder without audio: %v", e)
	}
	empty := t.TempDir()
	os.WriteFile(filepath.Join(empty, "audio.idx"), []byte("end 0 0\n"), 0640)
	os.WriteFile(filepath.Join(empty, "audio.pcm"), nil, 0640)
	if note, e := reduce_audio(t.Context(), empty, 1, 5); e != nil || note != "" {
		t.Errorf("no samples: %q %v", note, e)
	}
	if left, _ := filepath.Glob(filepath.Join(empty, "*")); len(left) != 0 {
		t.Errorf("no samples left %v", left)
	}
}

// silence_capture writes 300 frames, 5 s, audible only during frames lo..hi
func silence_capture(t *testing.T, lo, hi uint64) string {
	t.Helper()
	dir := t.TempDir()
	if e := fake_audio(dir, 300, 100); e != nil {
		t.Fatal(e)
	}
	pcm, _ := os.ReadFile(filepath.Join(dir, "audio.pcm"))
	start := 0
	for f := uint64(0); f <= 301; f++ {
		end := start + fake_count(f)
		if f < lo || f > hi {
			clear(pcm[4*start : 4*end])
		}
		start = end
	}
	os.WriteFile(filepath.Join(dir, "audio.pcm"), pcm, 0640)
	return dir
}

func TestReduceAudioSilent(t *testing.T) {
	need_ffmpeg(t)
	cases := []struct {
		lo, hi, from uint64
		keep         bool
	}{
		{1, 300, 1, true},
		{1, 0, 1, false},     // all zeros
		{1, 99, 100, false},  // sound only before the compared frames
		{200, 229, 1, true},  // 9 audible blocks of 47
		{200, 200, 1, false}, // 4 audible blocks of 47
	}
	for _, c := range cases {
		dir := silence_capture(t, c.lo, c.hi)
		note, e := reduce_audio(t.Context(), dir, c.from, 300)
		if e != nil {
			t.Fatal(e)
		}
		if _, e = os.Stat(filepath.Join(dir, audio_crc_name)); e != nil {
			t.Errorf("%+v: no %s", c, audio_crc_name)
		}
		switch {
		case c.keep && note != "":
			t.Errorf("%+v rejected: %q", c, note)
		case !c.keep && !strings.HasPrefix(note, "audio too silent"):
			t.Errorf("%+v accepted: %q", c, note)
		}
	}
}

func TestLoudness(t *testing.T) {
	sine := func(secs, amp float64, rate int) []byte {
		var pcm []byte
		for i := 0; i < int(secs*float64(rate)); i++ {
			v := uint16(int16(amp * 32767 * math.Sin(2*math.Pi*1000*float64(i)/float64(rate))))
			pcm = binary.LittleEndian.AppendUint16(binary.LittleEndian.AppendUint16(pcm, v), v)
		}
		return pcm
	}
	if l := measure_loudness(nil, audio_rate); l.blocks != 0 || !math.IsNaN(l.lufs) {
		t.Errorf("no samples: %+v", l)
	}
	// each rate measures 420 s of audio, so they run in parallel
	for _, rate := range []int{48000, audio_rate} {
		t.Run(strconv.Itoa(rate), func(t *testing.T) {
			t.Parallel()
			// BS.1770: a 0 dBFS 1 kHz sine reads -3.01 LUFS in one channel, 0 in both
			tone := sine(20, 1, rate)
			l := measure_loudness(tone, rate)
			if math.Abs(l.lufs) > 0.05 || l.audible != l.blocks {
				t.Errorf("%d Hz: %.2f LUFS, %d/%d audible", rate, l.lufs, l.audible, l.blocks)
			}
			quiet := append(append(make([]byte, 4*200*rate), tone...), make([]byte, 4*200*rate)...)
			q := measure_loudness(quiet, rate)
			if math.Abs(q.lufs-l.lufs) > 0.1 || q.audible_ratio() > 0.06 {
				t.Errorf("%d Hz with silence: %.2f LUFS, %.2f audible", rate, q.lufs, q.audible_ratio())
			}
		})
	}
}

func TestReduceAudioErrors(t *testing.T) {
	cases := map[string]string{
		"0 0\n1 2\n2 4\nend 8 1\n":      "lacks frame 3",
		"0 0\n1 2\n2 4\n3 6\nend 8 1\n": "lacks frame 4",
		"0 0\n1 2\n2 4\n3 6\nend 9 1\n": "has 32 bytes",
		"0 0\n1 2\n3 4\n4 6\nend 8 1\n": "lacks frame 2",
		"0 0\n2 2\n1 4\nend 8 1\n":      "line 3",
		"0 0\n1 2\n2 4\n3 6\n":          "no end line",
		"0 0\n1 2\n2 4\nend 8 1\n3 6\n": "after the end line",
	}
	for idx, want := range cases {
		dir := t.TempDir()
		os.WriteFile(filepath.Join(dir, "audio.idx"), []byte(idx), 0640)
		os.WriteFile(filepath.Join(dir, "audio.pcm"), make([]byte, 32), 0640)
		_, e := reduce_audio(t.Context(), dir, 1, 3)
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
	if a := p.Games["aaa/a1"].Audio; a == nil || a.GameVol != 0x20 || math.IsNaN(a.LUFS) || a.Peak > 0 || a.Peak < -1 {
		t.Errorf("a1 audio %+v", a)
	}
	if p.Games["aaa/a2"].Audio != nil {
		t.Error("a2 has no audio but reports a loudness")
	}
	report := format_github_summary(Summary{RunID: p.Commit, Games: []GameResult{{Core: "aaa", Setname: "a1", Outcome: Pass, Audio: p.Games["aaa/a1"].Audio}}}, "")
	if !strings.Contains(report, "## Audio levels") || !strings.Contains(report, "{ setname=\"a1\", value=0x") {
		t.Errorf("report without audio advice for %+v:\n%s", *p.Games["aaa/a1"].Audio, report)
	}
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
	lab.audio["a1"] = 0
	again(Fail, "audio too silent, 0% audible")
	os.Remove(filepath.Join(a1, "ref", audio_crc_name))
	os.Remove(filepath.Join(a1, "ref", "audio.flac"))
	again(Fail, "audio too silent, 0% audible")
	if _, e := os.Stat(filepath.Join(a1, "ref", audio_crc_name)); !os.IsNotExist(e) {
		t.Error("silent audio adopted into ref")
	}
	if _, e := os.Stat(filepath.Join(a1, "fail", "audio.flac")); e != nil {
		t.Error("the silent capture is not kept in fail/ for review")
	}
	lab.blank["a2"] = 2
	lab.audio["a1"] = 10
	os.Remove(filepath.Join(opts.Root, "log", p.Commit[:7]+".json"))
	p = run_games(t, opts, out)
	check_results(t, p, map[string]Outcome{"aaa/a1": Pass, "aaa/a2": Fail, "bbb/b1": Pass})
	if msg := p.Games["aaa/a2"].Message; msg != "video mostly blank, 2/2 frames blank" {
		t.Errorf("a2 message %q", msg)
	}
	if msg := p.Games["aaa/a1"].Message; msg != "audio adopted" {
		t.Errorf("a1 message %q", msg)
	}
}

func TestSilenceNote(t *testing.T) {
	dir := t.TempDir()
	for line, want := range map[string]string{
		"# frames 100-4000: -21.0 LUFS, 74% audible":                "",
		"# frames 100-4000: -21.0 LUFS, 7% audible, peak -2.4 dBFS": "audio too silent, 7% audible",
		"# frames 100-4000: no audible block, 0% audible":           "audio too silent, 0% audible",
		"# frames 100-4000: -40.2 LUFS, 9% audible":                 "audio too silent, 9% audible",
		"# frame samples crc32":                                     "",
	} {
		path := filepath.Join(dir, "audio.crc")
		os.WriteFile(path, []byte(line+"\n1 3200 00000000\n"), 0640)
		if got := silence_note(path); got != want {
			t.Errorf("%q: %q, want %q", line, got, want)
		}
	}
}

func TestAudioHeader(t *testing.T) {
	path := filepath.Join(t.TempDir(), "audio.crc")
	os.WriteFile(path, []byte("# frames 100-4000: -21.0 LUFS, 74% audible, peak -2.4 dBFS\n1 3200 00000000\n"), 0640)
	lufs, audible, peak, ok := audio_header(path)
	if !ok || lufs != -21 || audible != 0.74 || peak != -2.4 {
		t.Errorf("%v %v %v %v", lufs, audible, peak, ok)
	}
	os.WriteFile(path, []byte("1 3200 00000000\n"), 0640)
	if _, _, _, ok = audio_header(path); ok {
		t.Error("a file without the loudness line")
	}
}

func TestAdviseVolume(t *testing.T) {
	game := func(set string, lufs, peak float64, vol int) GameResult {
		return GameResult{Core: "c", Setname: set, Audio: &game_audio{LUFS: lufs, Peak: peak, GameVol: vol}}
	}
	games := []GameResult{
		game("ok", -22, -3, 0x80),
		game("trimmed", -23, -7, 0x40), // already at -23 through game_vol
		game("lowered", -30, -10, 0x40),
		game("quiet", -30, -10, 0x80),
		game("loud", -10, -1, 0x80),
		game("blast", 0, 0, 0x80),
		game("faint", -40, -20, 0x80),
		game("peaky", -30, -1, 0x80),
		game("unset", -10, -1, 0),
		{Core: "c", Setname: "mute"},
	}
	want := map[string]struct {
		vol    int
		result string
	}{
		"quiet":   {0xFF, "-24.0"},
		"loud":    {0x1D, "-22.9"},
		"blast":   {0x10, "-18.1, lower the core gain 4.9 dB"},
		"faint":   {0xFF, "-34.0, raise the core gain 11.0 dB"},
		"peaky":   {0x8F, "-29.0, peaks limit the gain"},
		"unset":   {0x1D, "-22.9"},
		"lowered": {0x8F, "-23.0"},
	}
	got := advise_volume(games)
	if len(got) != len(want) {
		t.Fatalf("%d games advised, want %d: %+v", len(got), len(want), got)
	}
	for _, a := range got {
		w, ok := want[a.set]
		if !ok || a.suggest != w.vol || a.result() != w.result {
			t.Errorf("%s: 0x%02X %q, want 0x%02X %q", a.set, a.suggest, a.result(), w.vol, w.result)
		}
	}
	var b strings.Builder
	format_volume_advice(&b, got)
	for _, s := range []string{"## Audio levels", "7 games play more than 2 LU away from the -23 LUFS target",
		"| `c/peaky` | -30.0 | -1.0 | 0x80 | 0x8F | -29.0, peaks limit the gain |",
		"| `c/lowered` | -30.0 | -10.0 | 0x40 | 0x8F | -23.0 |",
		"`cores/c/cfg/mame2mra.toml`", `{ setname="blast", value=0x10 },`} {
		if !strings.Contains(b.String(), s) {
			t.Errorf("the report lacks %q:\n%s", s, b.String())
		}
	}
	b.Reset()
	format_volume_advice(&b, advise_volume(games[:2]))
	if b.Len() != 0 {
		t.Errorf("a report for games at the target: %s", b.String())
	}
}

func TestBlankFrames(t *testing.T) {
	img := image.NewRGBA(image.Rect(0, 0, 20, 10))
	if !is_blank(img) {
		t.Error("an empty frame is not blank")
	}
	img.Set(3, 3, color.RGBA{255, 255, 255, 255})
	if !is_blank(img) {
		t.Error("1 pixel in 200 is not blank")
	}
	img.Set(4, 3, color.RGBA{255, 255, 255, 255})
	if is_blank(img) {
		t.Error("2 pixels in 200 are blank")
	}
	for x := range 20 {
		for y := range 10 {
			img.Set(x, y, color.RGBA{0, 0, 200, 255})
		}
	}
	if !is_blank(img) {
		t.Error("a frame of one colour is not blank")
	}
}
