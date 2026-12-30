/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"bytes"
	"encoding/binary"
	"image"
	"image/color"
	"image/png"
	"io"
	"math"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// write_game_png writes a frame that is not blank: c with one pixel inverted
func write_game_png(t *testing.T, path string, c color.RGBA) {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, 4, 4))
	for i := range img.Pix {
		img.Pix[i] = []uint8{c.R, c.G, c.B, 255}[i%4]
	}
	img.Set(0, 0, color.RGBA{^c.R, ^c.G, ^c.B, 255})
	var data bytes.Buffer
	png.Encode(&data, img)
	if e := os.MkdirAll(filepath.Dir(path), 0750); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(path, data.Bytes(), 0640); e != nil {
		t.Fatal(e)
	}
}

func write_test_png(t *testing.T, path string, c color.RGBA) {
	t.Helper()
	if e := os.MkdirAll(filepath.Dir(path), 0750); e != nil {
		t.Fatal(e)
	}
	img := image.NewRGBA(image.Rect(0, 0, 4, 4))
	for i := range img.Pix {
		img.Pix[i] = []uint8{c.R, c.G, c.B, 255}[i%4]
	}
	f, e := os.Create(path)
	if e != nil {
		t.Fatal(e)
	}
	defer f.Close()
	if e = png.Encode(f, img); e != nil {
		t.Fatal(e)
	}
}

func TestRejectReplacesOlderRejected(t *testing.T) {
	root := t.TempDir()
	red, blue := color.RGBA{255, 0, 0, 255}, color.RGBA{0, 0, 255, 255}
	write_test_png(t, filepath.Join(root, "cps1", "sf2", "rejected", "frame_00000100.png"), red)
	write_test_png(t, filepath.Join(root, "cps1", "sf2", "new", "frame_00000200.png"), blue)
	if e := Reject(root, []string{"sf2"}, io.Discard); e != nil {
		t.Fatal(e)
	}
	if _, e := os.Stat(filepath.Join(root, "cps1", "sf2", "rejected", "frame_00000200.png")); e != nil {
		t.Error(e)
	}
	for _, path := range []string{"rejected/frame_00000100.png", "new"} {
		if _, e := os.Stat(filepath.Join(root, "cps1", "sf2", path)); e == nil {
			t.Errorf("%s is still there", path)
		}
	}
	if log, _ := os.ReadFile(filepath.Join(root, "cps1", "sf2", "log")); !strings.HasSuffix(string(log), " manual        REJECT      --------\n") {
		t.Errorf("log is %q", log)
	}
	if e := Reject(root, []string{"sf2"}, io.Discard); e == nil {
		t.Error("rejecting a game with nothing pending did not fail")
	}
}

func TestPublishSlotClearsRejected(t *testing.T) {
	root := t.TempDir()
	game := filepath.Join(root, "cps1", "sf2")
	write_test_png(t, filepath.Join(game, "rejected", "frame_00000100.png"), color.RGBA{})
	src := t.TempDir()
	write_test_png(t, filepath.Join(src, "MiSTer.log"), color.RGBA{})
	r := &runner{}
	if e := r.publish_slot(game, "error", src); e != nil {
		t.Fatal(e)
	}
	if !is_dir(filepath.Join(game, "rejected")) {
		t.Error("an error removed rejected")
	}
	if e := r.publish_slot(game, "new", src); e != nil {
		t.Fatal(e)
	}
	if is_dir(filepath.Join(game, "rejected")) {
		t.Error("a new result kept rejected")
	}
}

func TestReviewPagesAndActions(t *testing.T) {
	root := t.TempDir()
	red, blue := color.RGBA{255, 0, 0, 255}, color.RGBA{0, 0, 255, 255}
	write_test_png(t, filepath.Join(root, "cps1", "ffight", "new", "frame_00000100.png"), red)
	write_game_png(t, filepath.Join(root, "cps1", "sf2", "ref", "frame_00000100.png"), red)
	write_game_png(t, filepath.Join(root, "cps1", "sf2", "fail", "frame_00000100.png"), blue)
	write_game_png(t, filepath.Join(root, "cps1", "sf2", "ref", "frame_00000200.png"), red)
	write_game_png(t, filepath.Join(root, "cps1", "sf2", "fail", "frame_00000200.png"), red)
	write_test_png(t, filepath.Join(root, "cps1", "kod", "new", "frame_00000100.png"), red)
	write_test_png(t, filepath.Join(root, "dd", "ddragon", "new", "frame_00000100.png"), red)
	server := httptest.NewServer(review_handler(root))
	defer server.Close()
	get := func(path string) (int, string) {
		r, e := http.Get(server.URL + path)
		if e != nil {
			t.Fatal(e)
		}
		defer r.Body.Close()
		body, _ := io.ReadAll(r.Body)
		return r.StatusCode, string(body)
	}
	post := func(path string, form url.Values, header bool) int {
		req, _ := http.NewRequest(http.MethodPost, server.URL+path, strings.NewReader(form.Encode()))
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		if header {
			req.Header.Set("X-Review", "1")
		}
		r, e := http.DefaultClient.Do(req)
		if e != nil {
			t.Fatal(e)
		}
		r.Body.Close()
		return r.StatusCode
	}
	if code, body := get("/"); code != 200 || !strings.Contains(body, `href="/core/cps1"`) || !strings.Contains(body, `href="/core/dd"`) {
		t.Fatalf("index %d %s", code, body)
	}
	code, body := get("/core/cps1")
	if code != 200 || !strings.Contains(body, "1/2 frames differ") || !strings.Contains(body, "/diff/cps1/sf2/frame_00000100.png") || !strings.Contains(body, `next: <a href="/core/dd">`) {
		t.Fatalf("core page %d %s", code, body)
	}
	if n := strings.Count(body, `<div class="player">`); n != 3 {
		t.Errorf("%d players for 3 games", n)
	}
	if !strings.Contains(body, `<div class="frame differs" data-frame="100">`) || !strings.Contains(body, `<div class="frame" data-frame="200">`) {
		t.Error("the player cannot read the frame numbers")
	}
	if strings.Contains(body, "/diff/cps1/sf2/frame_00000200.png") {
		t.Error("a matching frame has a difference image")
	}
	if !strings.Contains(body, `<span class="bad">1/2 frames differ</span>`) {
		t.Error("the differing frames are not marked")
	}
	if strings.Contains(body, " checked") {
		t.Error("an exclude box starts ticked")
	}
	if !strings.Contains(body, "if (a != e.target) a.pause()") {
		t.Error("starting a player does not stop the others")
	}
	if !strings.Contains(body, `data-next="/core/dd"`) {
		t.Error("the core page does not give the next core")
	}
	if code, _ := get("/diff/cps1/sf2/frame_00000100.png"); code != 200 {
		t.Errorf("diff image %d", code)
	}
	for _, path := range []string{"/file/cps1/sf2/../../x", "/file/log/x/new/a.png", "/core/.x", "/file/cps1/sf2/tmp/a.png"} {
		if code, _ := get(path); code == 200 {
			t.Errorf("%s was served", path)
		}
	}
	if code := post("/accept", url.Values{"core": {"cps1"}, "set": {"ffight", "kod"}}, false); code == 200 {
		t.Error("accepted without the review header")
	}
	if code := post("/accept", url.Values{"core": {"cps1"}, "set": {"../dd"}}, true); code == 200 {
		t.Error("accepted a path")
	}
	lock, e := lock_regression(root)
	if e != nil {
		t.Fatal(e)
	}
	if code := post("/accept", url.Values{"core": {"cps1"}, "set": {"ffight"}}, true); code != http.StatusConflict {
		t.Errorf("accepted during a regression: %d", code)
	}
	lock.Close()
	if code := post("/accept", url.Values{"core": {"cps1"}, "set": {"ffight", "kod"}}, true); code != 200 {
		t.Errorf("bulk accept %d", code)
	}
	if code := post("/reject", url.Values{"core": {"cps1"}, "set": {"sf2"}}, true); code != 200 {
		t.Errorf("reject %d", code)
	}
	for _, path := range []string{"cps1/ffight/ref", "cps1/kod/ref", "cps1/sf2/rejected", "cps1/sf2/ref"} {
		if !is_dir(filepath.Join(root, path)) {
			t.Errorf("%s is missing", path)
		}
	}
	if _, body = get("/core/cps1"); !strings.Contains(body, "Nothing waits for review") || !strings.Contains(body, "Rejected") {
		t.Errorf("core page after the actions: %s", body)
	}
}

func TestReviewRefs(t *testing.T) {
	root := t.TempDir()
	red, blue := color.RGBA{255, 0, 0, 255}, color.RGBA{0, 0, 255, 255}
	write_game_png(t, filepath.Join(root, "cps1", "sf2", "ref", "frame_00000100.png"), red)
	write_game_png(t, filepath.Join(root, "cps1", "sf2", "fail", "frame_00000100.png"), blue)
	write_game_png(t, filepath.Join(root, "cps1", "ffight", "ref", "frame_00000100.png"), red)
	write_game_png(t, filepath.Join(root, "cps1", "ffight", "rejected", "frame_00000100.png"), blue)
	server := httptest.NewServer(review_handler(root))
	defer server.Close()
	get := func(path string) string {
		r, e := http.Get(server.URL + path)
		if e != nil {
			t.Fatal(e)
		}
		defer r.Body.Close()
		body, _ := io.ReadAll(r.Body)
		if r.StatusCode != 200 {
			t.Fatalf("%s: %d %s", path, r.StatusCode, body)
		}
		return string(body)
	}
	reject := func(set string) int {
		form := url.Values{"core": {"cps1"}, "set": {set}}
		req, _ := http.NewRequest(http.MethodPost, server.URL+"/reject-ref", strings.NewReader(form.Encode()))
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		req.Header.Set("X-Review", "1")
		r, e := http.DefaultClient.Do(req)
		if e != nil {
			t.Fatal(e)
		}
		r.Body.Close()
		return r.StatusCode
	}
	if body := get("/"); !strings.Contains(body, `<a href="/refs/cps1">2</a>`) {
		t.Errorf("index does not link the references: %s", body)
	}
	body := get("/refs/cps1")
	if !strings.Contains(body, "/file/cps1/ffight/ref/frame_00000100.png") || !strings.Contains(body, "reject_ref('cps1','ffight')") {
		t.Errorf("references page misses ffight: %s", body)
	}
	if n := strings.Count(body, `<div class="player">`); n != 2 || !strings.Contains(body, `<div class="frame" data-frame="100">`) {
		t.Errorf("%d players for 2 references", n)
	}
	if strings.Contains(body, "reject_ref('cps1','sf2')") || !strings.Contains(body, "has fail frames") {
		t.Errorf("sf2 has fail frames but its reference can be rejected: %s", body)
	}
	if code := reject("sf2"); code == 200 {
		t.Error("rejected a reference with fail frames waiting")
	}
	if !is_dir(filepath.Join(root, "cps1", "sf2", "ref")) {
		t.Error("sf2 lost its reference")
	}
	if code := reject("ffight"); code != 200 {
		t.Fatalf("reject ffight reference: %d", code)
	}
	game := filepath.Join(root, "cps1", "ffight")
	if is_dir(filepath.Join(game, "ref")) {
		t.Error("ffight keeps ref")
	}
	same, e := same_png(filepath.Join(root, "cps1", "sf2", "ref", "frame_00000100.png"), filepath.Join(game, "rejected", "frame_00000100.png"))
	if e != nil || !same {
		t.Error("rejected/ does not hold the old reference")
	}
	if log, _ := os.ReadFile(filepath.Join(game, "log")); !strings.HasSuffix(string(log), " manual        REJECT-REF  --------\n") {
		t.Errorf("log is %q", log)
	}
	if body := get("/refs/cps1"); strings.Contains(body, "/file/cps1/ffight/ref/") {
		t.Error("references page still shows ffight")
	}
}

func TestReviewAudio(t *testing.T) {
	root := t.TempDir()
	game := filepath.Join(root, "circus", "circusc")
	red := color.RGBA{255, 0, 0, 255}
	for _, slot := range []string{"ref", "fail"} {
		write_game_png(t, filepath.Join(game, slot, "frame_00000002.png"), red)
		os.WriteFile(filepath.Join(game, slot, "audio.flac"), []byte("fLaC"), 0640)
	}
	os.WriteFile(filepath.Join(game, "ref", audio_crc_name), []byte("1 3 00000001\n2 3 00000002\n3 3 00000003\n"), 0640)
	os.WriteFile(filepath.Join(game, "fail", audio_crc_name), []byte("1 3 00000009\n2 3 00000002\n3 3 00000004\n"), 0640)
	quiet := filepath.Join(root, "circus", "quiet")
	write_game_png(t, filepath.Join(quiet, "fail", "frame_00000002.png"), red)
	os.WriteFile(filepath.Join(quiet, "fail", audio_crc_name), []byte("# frames 2-3: -50.0 LUFS, 4% audible\n2 3 00000002\n3 3 00000004\n"), 0640)
	server := httptest.NewServer(review_handler(root))
	defer server.Close()
	res, e := http.Get(server.URL + "/core/circus")
	if e != nil {
		t.Fatal(e)
	}
	page, _ := io.ReadAll(res.Body)
	res.Body.Close()
	for _, want := range []string{"<span>0/1 frames differ</span> · <span class=\"bad\">audio 1/2 frames differ</span>", "fail · <span class=\"bad\">audio too silent, 4% audible</span>",
		`ref <audio controls preload="none" data-last="2" src="/file/circus/circusc/ref/audio.flac">`,
		`capture <audio controls preload="none" data-last="2" src="/file/circus/circusc/fail/audio.flac">`} {
		if !strings.Contains(string(page), want) {
			t.Errorf("the page lacks %q", want)
		}
	}
	res, e = http.Get(server.URL + "/file/circus/circusc/fail/audio.flac")
	if e != nil {
		t.Fatal(e)
	}
	res.Body.Close()
	if res.Header.Get("Content-Type") != "audio/flac" {
		t.Errorf("FLAC served as %q", res.Header.Get("Content-Type"))
	}
}

func TestReviewLevels(t *testing.T) {
	need_ffmpeg(t)
	root := t.TempDir()
	red := color.RGBA{255, 0, 0, 255}
	game := filepath.Join(root, "circus", "circusc")
	for _, slot := range []string{"ref", "fail"} {
		write_game_png(t, filepath.Join(game, slot, "frame_00000002.png"), red)
		os.WriteFile(filepath.Join(game, slot, "audio.flac"), []byte("fLaC"), 0640)
	}
	os.WriteFile(filepath.Join(game, "ref", audio_crc_name), []byte("# frames 2-3: -21.0 LUFS, 74% audible, peak -2.4 dBFS\n2 3 00000001\n3 3 00000002\n"), 0640)
	os.WriteFile(filepath.Join(game, "fail", audio_crc_name), []byte("# frames 2-3: -15.0 LUFS, 80% audible, peak -0.1 dBFS\n# snd_peak 2 of 6 replay samples\n2 3 00000001\n3 3 00000002\n"), 0640)
	// a reference from before the loudness line: a 1 kHz sine at -12 dBFS in both channels reads -12 LUFS
	old := filepath.Join(root, "circus", "old")
	var pcm []byte
	for i := range 2 * audio_rate {
		v := uint16(int16(0.25 * 32767 * math.Sin(2*math.Pi*1000*float64(i)/audio_rate)))
		pcm = binary.LittleEndian.AppendUint16(binary.LittleEndian.AppendUint16(pcm, v), v)
	}
	write_game_png(t, filepath.Join(old, "ref", "frame_00000002.png"), red)
	write_game_png(t, filepath.Join(old, "fail", "frame_00000002.png"), red)
	if e := write_flac(t.Context(), pcm, filepath.Join(old, "ref", "audio.flac")); e != nil {
		t.Fatal(e)
	}
	os.WriteFile(filepath.Join(old, "ref", audio_crc_name), []byte("2 3 00000001\n"), 0640)
	os.WriteFile(filepath.Join(old, "fail", "audio.flac"), []byte("fLaC"), 0640)
	os.WriteFile(filepath.Join(old, "fail", audio_crc_name), []byte("# frames 2-3: -12.0 LUFS, 100% audible, peak -12.0 dBFS\n2 3 00000001\n"), 0640)
	fresh := filepath.Join(root, "circus", "fresh")
	write_game_png(t, filepath.Join(fresh, "new", "frame_00000002.png"), red)
	os.WriteFile(filepath.Join(fresh, "new", "audio.flac"), []byte("fLaC"), 0640)
	os.WriteFile(filepath.Join(fresh, "new", audio_crc_name), []byte("# frames 2-3: no audible block, 0% audible\n# snd_peak 0 of 3 replay samples\n2 3 00000001\n"), 0640)

	if l, ok := slot_level(filepath.Join(old, "ref")); !ok || math.Abs(l.LUFS+12) > 0.1 || math.Abs(l.Peak+12) > 0.2 || l.Audible != 1 {
		t.Errorf("level measured from audio.flac: %+v %v", l, ok)
	}
	server := httptest.NewServer(review_handler(root))
	defer server.Close()
	res, e := http.Get(server.URL + "/core/circus")
	if e != nil {
		t.Fatal(e)
	}
	page, _ := io.ReadAll(res.Body)
	res.Body.Close()
	for _, want := range []string{
		"<tr><td>ref</td><td>-21.0 LUFS</td><td>-2.4 dBFS</td><td>74%</td><td>–</td></tr>",
		"<tr><td>capture</td><td>-15.0 LUFS</td><td>-0.1 dBFS</td><td>80%</td><td class=\"changed\">under 0.1 ms</td></tr>",
		`<tr><td>change</td><td class="changed">&#43;6.0 dB</td><td>&#43;2.3 dB</td><td>-</td><td></td></tr>`,
		"<tr><td>ref</td><td>-12.0 LUFS</td>",
		`<tr><td>change</td><td>&#43;0.0 dB</td>`,
		"<tr><td>capture</td><td>silent</td><td>-</td><td>0%</td><td>none</td></tr>",
	} {
		if !strings.Contains(string(page), want) {
			t.Errorf("the page lacks %q", want)
		}
	}
	if strings.Count(string(page), "<tr><td>change</td>") != 2 {
		t.Error("a new game without a reference has a change row")
	}
}

func TestReviewFoldsMatchingVideo(t *testing.T) {
	root := t.TempDir()
	red, blue := color.RGBA{255, 0, 0, 255}, color.RGBA{0, 0, 255, 255}
	write_game_png(t, filepath.Join(root, "cps1", "sf2", "ref", "frame_00000100.png"), red)
	write_game_png(t, filepath.Join(root, "cps1", "sf2", "fail", "frame_00000100.png"), red)
	write_game_png(t, filepath.Join(root, "cps1", "kod", "ref", "frame_00000100.png"), red)
	write_game_png(t, filepath.Join(root, "cps1", "kod", "fail", "frame_00000100.png"), blue)
	// mvsc matches ref frame by frame but lacks one ref frame
	write_game_png(t, filepath.Join(root, "cps1", "mvsc", "ref", "frame_00000100.png"), red)
	write_game_png(t, filepath.Join(root, "cps1", "mvsc", "ref", "frame_00000200.png"), red)
	write_game_png(t, filepath.Join(root, "cps1", "mvsc", "fail", "frame_00000100.png"), red)
	page, e := review_core_page(root, "cps1")
	if e != nil {
		t.Fatal(e)
	}
	for _, g := range page.Games {
		if want := g.Set == "sf2"; g.VideoPass() != want {
			t.Errorf("%s: VideoPass=%v", g.Set, !want)
		}
		if g.Set == "mvsc" && (g.Last != 100 || g.RefLast != 200) {
			t.Errorf("mvsc ends at %d and its ref at %d", g.Last, g.RefLast)
		}
	}
	server := httptest.NewServer(review_handler(root))
	defer server.Close()
	r, e := http.Get(server.URL + "/core/cps1")
	if e != nil {
		t.Fatal(e)
	}
	defer r.Body.Close()
	body, _ := io.ReadAll(r.Body)
	if n := strings.Count(string(body), "<details><summary>video matches ref: 1 frames</summary>"); n != 1 {
		t.Errorf("%d folded games, expected 1", n)
	}
	if !strings.Contains(string(body), "/diff/cps1/kod/frame_00000100.png") {
		t.Error("the differing game lost its frames")
	}
	if n := strings.Count(string(body), "</details>"); n != 1 {
		t.Errorf("%d closing tags, expected 1", n)
	}
	if !strings.Contains(string(body), `<span class="bad">ref has 2 frames</span>`) {
		t.Error("a missing ref frame is not reported")
	}
}
