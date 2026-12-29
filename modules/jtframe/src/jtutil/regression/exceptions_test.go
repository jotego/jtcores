/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"image/color"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

const a1_exception = "exceptions:\n  - { setname: a1, snd_peak: 400, reason: loud effect }\n"

func write_exceptions(t *testing.T, source, core, data string) {
	t.Helper()
	path := filepath.Join(source, "cores", core, "cfg", core_exceptions_name)
	if e := os.MkdirAll(filepath.Dir(path), 0750); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(path, []byte(data), 0640); e != nil {
		t.Fatal(e)
	}
}

func TestParseExceptions(t *testing.T) {
	games, e := parse_exceptions([]byte(a1_exception))
	if e != nil || len(games) != 1 || games["a1"] == nil || games["a1"].SndPeak != 400 || games["a1"].Reason != "loud effect" {
		t.Errorf("%+v %v", games, e)
	}
	if games, e = parse_exceptions(nil); e != nil || len(games) != 0 {
		t.Errorf("empty file: %+v %v", games, e)
	}
	for name, data := range map[string]string{
		"no setname":  "exceptions: [{ snd_peak: 4, reason: x }]",
		"no limit":    "exceptions: [{ setname: a1, reason: x }]",
		"no reason":   "exceptions: [{ setname: a1, snd_peak: 4 }]",
		"table mark":  "exceptions: [{ setname: a1, snd_peak: 4, reason: 'x | y' }]",
		"unknown key": "exceptions: [{ setname: a1, snd_peak: 4, reason: x, volume: 3 }]",
		"repeated":    a1_exception + "  - { setname: a1, snd_peak: 4, reason: x }\n",
	} {
		if _, e = parse_exceptions([]byte(data)); e == nil {
			t.Errorf("%s was accepted", name)
		}
	}
}

func TestExceptionLimit(t *testing.T) {
	x := &game_exception{Setname: "a1", SndPeak: 400, Reason: "loud effect"}
	for _, test := range []struct {
		x     *game_exception
		peaks uint32
		want  bool
	}{{nil, 0, true}, {nil, 1, false}, {x, 0, true}, {x, 400, true}, {x, 401, false}} {
		if got := test.x.allows(&test.peaks); got != test.want {
			t.Errorf("%+v with %d: %v", test.x, test.peaks, got)
		}
		game := GameResult{Core: "aaa", Setname: "a1", Outcome: Pass, SndPeak: &test.peaks, Exception: test.x, Audio: &game_audio{LUFS: -30, Peak: -12, GameVol: 0x80}}
		if advised := len(advise_volume([]GameResult{game})) > 0; advised != test.want {
			t.Errorf("%+v with %d: volume advice %v", test.x, test.peaks, advised)
		}
		game.Audio.LUFS = -23
		summary := Summary{Status: "complete", Games: []GameResult{game}, Coverage: map[string]int{"pass": 1}}
		if summary.is_clean() != test.want {
			t.Errorf("%+v with %d: clean %v", test.x, test.peaks, summary.is_clean())
		}
		row := review_row{Marks: map[string]bool{}}
		row.set_audio(&progress_game{Audio: game.Audio, SndPeak: &test.peaks, Exception: test.x}, "run")
		if row.Marks["saturation"] == test.want {
			t.Errorf("%+v with %d: saturation mark %v", test.x, test.peaks, row.Marks["saturation"])
		}
		report := format_github_summary(summary, "")
		if got := strings.Contains(report, "| `aaa/a1` | 400 | 400 | loud effect |"); got != (test.peaks == 400) {
			t.Errorf("%+v with %d: accepted in the report %v", test.x, test.peaks, got)
		}
		if got := strings.Contains(report, "Check the channel gains"); got == test.want {
			t.Errorf("%+v with %d: warning in the report %v", test.x, test.peaks, got)
		}
	}
	if !x.allows(nil) {
		t.Error("a game without telemetry is not allowed")
	}
}

func TestRunReadsExceptionsOfTheBuild(t *testing.T) {
	need_ffmpeg(t)
	lab := new_lab()
	lab.audio["a1"], lab.audio["a2"] = 10, 10
	lab.peaks = map[string]uint32{"a1": 390, "a2": 390}
	opts, out := fake_run(t, lab, "m1")
	write_exceptions(t, opts.Source, "aaa", a1_exception)
	for _, args := range [][]string{{"add", "cores"}, {"-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "-m", "x"}} {
		if msg, e := exec.Command("git", append([]string{"-C", opts.Source}, args...)...).CombinedOutput(); e != nil {
			t.Fatalf("git: %v %s", e, msg)
		}
	}
	zips, _ := filepath.Glob(filepath.Join(opts.Builds, "*.zip"))
	sha, _ := exec.Command("git", "-C", opts.Source, "rev-parse", "--short=7", "HEAD").Output()
	if e := os.Rename(zips[0], filepath.Join(opts.Builds, strings.TrimSpace(string(sha))+".zip")); e != nil {
		t.Fatal(e)
	}
	write_exceptions(t, opts.Source, "aaa", "exceptions: [{ setname: a2, snd_peak: 1, reason: not in the build }]")
	p := run_games(t, opts, out)
	a1, a2 := p.Games["aaa/a1"], p.Games["aaa/a2"]
	if a1.Exception == nil || a1.Exception.SndPeak != 400 || !a1.Exception.allows(a1.SndPeak) {
		t.Errorf("a1 %+v", a1)
	}
	if a2.Exception != nil || a2.Exception.allows(a2.SndPeak) {
		t.Errorf("a2 %+v", a2)
	}
}

func TestManualRunReadsWorkingTreeExceptions(t *testing.T) {
	opts, _ := fake_run(t, new_lab(), "m1")
	r := &runner{Options: opts, set_core: map[string]string{"a1": "aaa"}}
	if games, e := r.load_exceptions("aaa"); e != nil || len(games) != 0 {
		t.Errorf("no file: %+v %v", games, e)
	}
	write_exceptions(t, opts.Source, "aaa", a1_exception)
	if games, e := r.load_exceptions("aaa"); e != nil || games["a1"] == nil {
		t.Errorf("%+v %v", games, e)
	}
	write_exceptions(t, opts.Source, "aaa", "exceptions: [{ setname: a1 }]")
	if _, e := r.load_exceptions("aaa"); e == nil || !strings.Contains(e.Error(), "reg.yaml of aaa") {
		t.Errorf("bad file: %v", e)
	}
}

func TestReviewPagesAcceptSaturation(t *testing.T) {
	root := t.TempDir()
	peaks := uint32(300)
	audio := &game_audio{LUFS: -23, Peak: -6, GameVol: 0x80}
	for _, path := range []string{"aaa/a1/ref", "aaa/a1/fail", "aaa/a2/ref", "aaa/a2/fail"} {
		dir := filepath.Join(root, path)
		write_game_png(t, filepath.Join(dir, "frame_00000100.png"), color.RGBA{255, 0, 0, 255})
		for name, data := range map[string]string{audio_flac_name: "", audio_crc_name: "# frames 100-200: -23.0 LUFS, 60% audible, peak -6.0 dBFS\n# snd_peak 300 of 9000 replay samples\n"} {
			if e := os.WriteFile(filepath.Join(dir, name), []byte(data), 0640); e != nil {
				t.Fatal(e)
			}
		}
	}
	write_run(t, root, "aaaaaaa", time.Now(), map[string]*progress_game{
		"aaa/a1": {Result: Fail, Audio: audio, SndPeak: &peaks, Exception: &game_exception{SndPeak: 400, Reason: "loud effect"}},
		"aaa/a2": {Result: Fail, Audio: audio, SndPeak: &peaks},
	})
	core, e := review_core_page(root, "aaa")
	if e != nil {
		t.Fatal(e)
	}
	refs, e := review_refs_page(root, "aaa")
	if e != nil {
		t.Fatal(e)
	}
	for _, games := range [][]review_game{core.Games, refs.Refs} {
		if len(games) != 2 {
			t.Fatalf("%d games", len(games))
		}
		for _, g := range games {
			for _, level := range g.Levels {
				if want := g.Set == "a2" && level.Name != "change"; level.Clipped != want {
					t.Errorf("%s %s %s: clipped %v", g.Slot, g.Set, level.Name, level.Clipped)
				}
			}
		}
	}
}

func TestCoreExceptionFiles(t *testing.T) {
	cores := filepath.Join("..", "..", "..", "..", "..", "cores")
	files, _ := filepath.Glob(filepath.Join(cores, "*", "cfg", core_exceptions_name))
	for _, path := range files {
		data, e := os.ReadFile(path)
		if e != nil {
			t.Fatal(e)
		}
		games, e := parse_exceptions(data)
		if e != nil {
			t.Errorf("%s: %v", path, e)
		}
		for set := range games {
			if _, e = os.Stat(filepath.Join(filepath.Dir(path), "..", "ver", set, "reg.cab")); e != nil {
				t.Errorf("%s: %v", path, e)
			}
		}
	}
}
