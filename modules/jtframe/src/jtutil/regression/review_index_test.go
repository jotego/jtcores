/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"encoding/json"
	"image/color"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
	"time"
)

func write_run(t *testing.T, root, name string, updated time.Time, games map[string]*progress_game) {
	t.Helper()
	data, e := json.Marshal(progress{Commit: name, Status: "complete", Updated: updated, Games: games})
	if e != nil {
		t.Fatal(e)
	}
	path := filepath.Join(root, "log", name+".json")
	if e = os.MkdirAll(filepath.Dir(path), 0750); e != nil {
		t.Fatal(e)
	}
	if e = os.WriteFile(path, data, 0640); e != nil {
		t.Fatal(e)
	}
}

func TestReviewIndexFilters(t *testing.T) {
	root := t.TempDir()
	red := color.RGBA{255, 0, 0, 255}
	for _, path := range []string{"cps1/sf2/ref", "cps1/sf2/fail", "cps1/kod/new", "cps1/ffight/ref", "s18/bloxeed/ref", "s18/shdancer/ref",
		"s18/shdancer/rejected", "toki/cabal/ref", "toki/cabal/error", "twin16/vulcan/ref"} {
		write_game_png(t, filepath.Join(root, path, "frame_00000100.png"), red)
	}
	zero, clipped, pop := uint32(0), uint32(6228), -15.9
	good := &game_audio{LUFS: -23.2, Peak: -6, GameVol: 0x80}
	now := time.Now()
	write_run(t, root, "aaaaaaa", now.Add(-time.Hour), map[string]*progress_game{
		"cps1/ffight":   {Result: Pass, Audio: &game_audio{LUFS: -40, Peak: -20, GameVol: 0x80}, SndPeak: &clipped},
		"toki/cabal":    {Result: Pass, Audio: good, SndPeak: &zero, StartPop: &pop},
		"twin16/vulcan": {Result: Pass, Audio: good, SndPeak: &clipped},
		"gone/gone":     {Result: Pass, Audio: good, SndPeak: &clipped},
	})
	write_run(t, root, "bbbbbbb", now, map[string]*progress_game{
		"cps1/ffight":   {Result: Pass, Audio: good, SndPeak: &zero},
		"cps1/sf2":      {Result: Fail, Message: "2 of 40 frames differ", Audio: &game_audio{LUFS: -30, Peak: -12, GameVol: 0x40}, SndPeak: &zero},
		"s18/bloxeed":   {Result: Pass, Audio: &game_audio{LUFS: -27.5, Peak: -1.9, GameVol: 0xFF}, SndPeak: &zero},
		"toki/cabal":    {Result: Error, Message: "no answer"},
		"twin16/vulcan": {Result: Pending},
	})
	if e := os.WriteFile(filepath.Join(root, "log", "broken.json"), []byte("{"), 0640); e != nil {
		t.Fatal(e)
	}
	server := httptest.NewServer(review_handler(root))
	defer server.Close()
	get := func(path string) (int, string) {
		t.Helper()
		r, e := http.Get(server.URL + path)
		if e != nil {
			t.Fatal(e)
		}
		defer r.Body.Close()
		body, _ := io.ReadAll(r.Body)
		return r.StatusCode, string(body)
	}
	game_row := regexp.MustCompile(`<tr><td>(\w+)</td><td><a href="/core/`)
	for _, test := range []struct{ query, games string }{
		{"/", ""},
		{"/?show=unknown", ""},
		{"/?show=new", "kod"},
		{"/?show=fail", "sf2"},
		{"/?show=error", "cabal"},
		{"/?show=rejected", "shdancer"},
		{"/?show=ref", "ffight sf2 bloxeed shdancer cabal vulcan"},
		{"/?show=volume", "sf2 bloxeed"},
		{"/?show=saturation", "vulcan"},
		{"/?show=pop", "cabal"},
		{"/?show=new&show=fail&show=error", "kod sf2 cabal"},
		{"/?core=s18", "bloxeed shdancer"},
		{"/?core=cps1&show=volume", "sf2"},
	} {
		code, body := get(test.query)
		var games []string
		for _, m := range game_row.FindAllStringSubmatch(body, -1) {
			games = append(games, m[1])
		}
		if got := strings.Join(games, " "); code != 200 || got != test.games {
			t.Errorf("%s: %d %q, expected %q", test.query, code, got, test.games)
		}
		if strings.Contains(body, "%!") {
			t.Errorf("%s has a badly formatted value", test.query)
		}
	}
	if code, _ := get("/?core=../x"); code != 404 {
		t.Errorf("a path as core name gave %d", code)
	}
	_, body := get("/")
	for _, want := range []string{
		`href="/?show=volume&amp;show=saturation&amp;show=pop">audio problems <b>4</b>`,
		`href="/?show=new&amp;show=fail&amp;show=error">to review <b>3</b>`,
		`<a href="/?core=s18&amp;show=volume">1</a>`,
		`<a href="/refs/s18">2</a>`,
	} {
		if !strings.Contains(body, want) {
			t.Errorf("the first page lacks %q", want)
		}
	}
	_, body = get("/?show=volume&show=saturation&show=pop")
	for _, want := range []string{
		`class="chip on" href="/?show=saturation&amp;show=pop">volume <b>2</b>`,
		`class="chip on" href="/?show=volume&amp;show=saturation&amp;show=pop">audio problems`,
		`<td class="bad">-27.5</td><td>-1.9</td><td>0xFF</td><td>-27.5, raise the core gain 4.5 dB</td>`,
		`<td class="bad">-30.0</td><td>-12.0</td><td>0x40</td><td>0x8F: -23.0</td>`,
		`<td class="bad">32.4 ms</td><td></td><td>aaaaaaa</td>`,
		`<td class="bad">-15.9</td><td>aaaaaaa</td><td>no answer</td>`,
		`<td>2 of 40 frames differ</td>`,
		`href="/core/cps1#sf2">fail</a>`,
		`href="/core/toki#error-cabal">error</a>`,
	} {
		if !strings.Contains(body, want) {
			t.Errorf("the audio list lacks %q", want)
		}
	}
	for path, want := range map[string]string{"/core/cps1": `id="sf2"`, "/core/toki": `id="error-cabal"`, "/core/s18": `id="rejected"`, "/refs/s18": `id="bloxeed"`} {
		if _, body := get(path); !strings.Contains(body, want) {
			t.Errorf("%s has no anchor %s", path, want)
		}
	}
	ref := filepath.Join(root, "twin16", "vulcan", "ref")
	for name, data := range map[string]string{audio_flac_name: "", audio_crc_name: "# frames 100-200: -22.0 LUFS, 60% audible, peak -5.4 dBFS\n"} {
		if e := os.WriteFile(filepath.Join(ref, name), []byte(data), 0640); e != nil {
			t.Fatal(e)
		}
	}
	_, body = get("/refs/twin16")
	for _, want := range []string{
		`<td>ref</td><td>-22.0 LUFS</td><td>-5.4 dBFS</td><td>60%</td><td>–</td>`,
		`<td>last run, aaaaaaa</td><td>-23.2 LUFS</td><td>-6.0 dBFS</td><td>-</td><td class="changed">32.4 ms</td>`,
	} {
		if !strings.Contains(body, want) {
			t.Errorf("the reference page lacks %q", want)
		}
	}
	write_run(t, root, "ccccccc", now.Add(time.Hour), map[string]*progress_game{"twin16/vulcan": {Result: Pass, Audio: good, SndPeak: &zero}})
	if _, body = get("/?show=saturation"); strings.Contains(body, "vulcan") {
		t.Error("a newer run without saturation does not clear the mark")
	}
}

func TestSaturationTime(t *testing.T) {
	for samples, want := range map[uint32]string{0: "none", 1: "under 0.1 ms", 108: "0.6 ms", 49484: "257.7 ms", 384000: "2.0 s"} {
		if got := saturation_time(samples); got != want {
			t.Errorf("%d samples give %q, expected %q", samples, got, want)
		}
	}
}
