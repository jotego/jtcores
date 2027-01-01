/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"bufio"
	"fmt"
	"html/template"
	"image"
	"image/color"
	"image/png"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
)

// Review serves web pages to look at the frames waiting in new/ and fail/ and
// accept or reject them. Accepting and rejecting take the regression lock, so
// they fail while a regression runs
func Review(root, addr string, out io.Writer) error {
	fmt.Fprintf(out, "Reviewing %s at http://%s/ (Ctrl+C to stop)\n", root, addr)
	return http.ListenAndServe(addr, review_handler(root))
}

type review_game struct {
	Core, Set, Slot string
	Frames          []review_frame
	Differ          int
	RefFrames       int      // fail/ only: PNG frames in ref
	Last, RefLast   int      // last frame of the slot and, in fail/ only, of ref
	Files           []string // the non-PNG files of the slot, like Main logs
	Log             []string // last lines of the game log
	Audio, RefAudio bool     // audio.flac in the slot and in ref
	AudioDiffer     int      // fail/ only: frames whose audio differs from ref
	AudioTotal      int
	Reject          string // why the capture shows too little of the game
	Levels          []review_level
	Pending         string // ref only: the new or fail frames that wait for review
}

// VideoPass is true for a fail/ capture whose frames all match ref, so the
// page can fold them away and leave the audio in view
func (g review_game) VideoPass() bool {
	return g.Slot == "fail" && g.Differ == 0 && g.Reject == "" && len(g.Frames) > 0 &&
		g.RefFrames == len(g.Frames)
}

type review_frame struct {
	Name    string
	Frame   int
	Differs bool // fail/ only: the frame is not in ref or its pixels differ
	W, H    int
}

type review_page struct {
	Core     string
	Games    []review_game
	Errors   []review_game
	Rejected []review_game
	Next     string // next core with pending games
	Refs     []review_game
}

func review_handler(root string) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/" {
			http.NotFound(w, r)
			return
		}
		serve_index(root, w, r)
	})
	mux.HandleFunc("/core/", func(w http.ResponseWriter, r *http.Request) {
		core := strings.TrimPrefix(r.URL.Path, "/core/")
		if !review_name(core) {
			http.NotFound(w, r)
			return
		}
		page, e := review_core_page(root, core)
		if e != nil {
			http.Error(w, e.Error(), http.StatusInternalServerError)
			return
		}
		review_render(w, review_core_tmpl, page)
	})
	mux.HandleFunc("/refs/", func(w http.ResponseWriter, r *http.Request) {
		core := strings.TrimPrefix(r.URL.Path, "/refs/")
		if !review_name(core) {
			http.NotFound(w, r)
			return
		}
		page, e := review_refs_page(root, core)
		if e != nil {
			http.Error(w, e.Error(), http.StatusInternalServerError)
			return
		}
		review_render(w, review_refs_tmpl, page)
	})
	mux.HandleFunc("/file/", func(w http.ResponseWriter, r *http.Request) {
		parts := strings.Split(strings.TrimPrefix(r.URL.Path, "/file/"), "/")
		if len(parts) != 4 || !review_name(parts[0]) || !review_name(parts[1]) || !review_slot(parts[2]) || !review_file(parts[3]) {
			http.NotFound(w, r)
			return
		}
		switch {
		case strings.HasSuffix(parts[3], ".flac"):
			w.Header().Set("Content-Type", "audio/flac")
		case !strings.HasSuffix(parts[3], ".png"):
			w.Header().Set("Content-Type", "text/plain; charset=utf-8")
		}
		http.ServeFile(w, r, filepath.Join(root, parts[0], parts[1], parts[2], parts[3]))
	})
	mux.HandleFunc("/diff/", func(w http.ResponseWriter, r *http.Request) {
		parts := strings.Split(strings.TrimPrefix(r.URL.Path, "/diff/"), "/")
		if len(parts) != 3 || !review_name(parts[0]) || !review_name(parts[1]) || !review_file(parts[2]) || !strings.HasSuffix(parts[2], ".png") {
			http.NotFound(w, r)
			return
		}
		game := filepath.Join(root, parts[0], parts[1])
		img, e := diff_image(filepath.Join(game, "ref", parts[2]), filepath.Join(game, "fail", parts[2]))
		if e != nil {
			http.Error(w, e.Error(), http.StatusNotFound)
			return
		}
		w.Header().Set("Content-Type", "image/png")
		w.Header().Set("Cache-Control", "no-store")
		png.Encode(w, img)
	})
	action := func(name string, act func(string) (bool, error)) http.HandlerFunc {
		return func(w http.ResponseWriter, r *http.Request) {
			// a custom header cannot come from a plain cross-site form
			if r.Method != http.MethodPost || r.Header.Get("X-Review") != "1" {
				http.Error(w, "POST from the review page only", http.StatusMethodNotAllowed)
				return
			}
			if e := r.ParseForm(); e != nil {
				http.Error(w, e.Error(), http.StatusBadRequest)
				return
			}
			core, sets := r.PostForm.Get("core"), r.PostForm["set"]
			if !review_name(core) || len(sets) == 0 {
				http.Error(w, "missing core or set", http.StatusBadRequest)
				return
			}
			for _, set := range sets {
				if !review_name(set) {
					http.Error(w, "bad set name", http.StatusBadRequest)
					return
				}
			}
			lock, e := lock_regression(root)
			if e == errBusy {
				http.Error(w, "a regression is running: try again when it ends", http.StatusConflict)
				return
			}
			if e != nil {
				http.Error(w, e.Error(), http.StatusInternalServerError)
				return
			}
			defer lock.Close()
			var done []string
			for _, set := range sets {
				ok, e := act(filepath.Join(root, core, set))
				if e != nil {
					http.Error(w, fmt.Sprintf("%s/%s: %v (done: %s)", core, set, e, strings.Join(done, " ")), http.StatusInternalServerError)
					return
				}
				if ok {
					done = append(done, set)
				}
			}
			fmt.Fprintf(w, "%s: %s\n", name, strings.Join(done, " "))
		}
	}
	mux.HandleFunc("/accept", action("accepted", accept_game))
	mux.HandleFunc("/reject", action("rejected", reject_game))
	mux.HandleFunc("/reject-ref", action("reference rejected", reject_ref))
	return mux
}

func review_render(w http.ResponseWriter, t *template.Template, page any) {
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	if e := t.Execute(w, page); e != nil {
		fmt.Fprintf(w, "<p>%s</p>", template.HTMLEscapeString(e.Error()))
	}
}

func review_name(name string) bool {
	return name != "" && name != "log" && !strings.HasPrefix(name, ".") && safeComponent(name)
}

func review_slot(slot string) bool {
	return slot == "new" || slot == "fail" || slot == "ref" || slot == "error" || slot == "rejected"
}

func review_file(name string) bool {
	return name != "" && !strings.HasPrefix(name, ".") && !strings.ContainsAny(name, "/\\")
}

func review_dirs(dir string) []string {
	entries, _ := os.ReadDir(dir)
	var names []string
	for _, entry := range entries {
		if entry.IsDir() && review_name(entry.Name()) {
			names = append(names, entry.Name())
		}
	}
	sort.Strings(names)
	return names
}

func is_dir(path string) bool {
	info, e := os.Stat(path)
	return e == nil && info.IsDir()
}

func review_core_page(root, core string) (review_page, error) {
	page := review_page{Core: core}
	for _, set := range review_dirs(filepath.Join(root, core)) {
		game := filepath.Join(root, core, set)
		if slot := pending_slot(game); slot != "" {
			g, e := review_read_game(game, core, set, slot)
			if e != nil {
				return page, e
			}
			page.Games = append(page.Games, g)
		}
		for _, slot := range []string{"error", "rejected"} {
			if !is_dir(filepath.Join(game, slot)) {
				continue
			}
			g, e := review_read_game(game, core, set, slot)
			if e != nil {
				return page, e
			}
			if slot == "error" {
				page.Errors = append(page.Errors, g)
			} else {
				page.Rejected = append(page.Rejected, g)
			}
		}
	}
	accept_saturation(root, page.Games)
	rows, e := review_rows(root)
	if e != nil {
		return page, e
	}
	for _, row := range rows {
		if row.Core > core && row.has_any([]string{"new", "fail"}) {
			page.Next = row.Core
			break
		}
	}
	return page, nil
}

func review_refs_page(root, core string) (review_page, error) {
	page := review_page{Core: core}
	for _, set := range review_dirs(filepath.Join(root, core)) {
		game := filepath.Join(root, core, set)
		if !is_dir(filepath.Join(game, "ref")) {
			continue
		}
		g, e := review_read_game(game, core, set, "ref")
		if e != nil {
			return page, e
		}
		g.Pending = pending_slot(game)
		page.Refs = append(page.Refs, g)
	}
	for i, row := range accept_saturation(root, page.Refs) {
		if level, ok := row.last_run_level(); ok && page.Refs[i].Audio {
			page.Refs[i].Levels = append(page.Refs[i].Levels, level)
		}
	}
	return page, nil
}

func accept_saturation(root string, games []review_game) []review_row {
	rows := make([]review_row, len(games))
	for i, g := range games {
		rows[i] = review_row{Core: g.Core, Set: g.Set, Marks: map[string]bool{}}
	}
	add_run_data(root, rows)
	for i, row := range rows {
		for k := range games[i].Levels {
			level := &games[i].Levels[k]
			level.Clipped = !row.Exception.allows(level.peaks)
		}
	}
	return rows
}

func review_read_game(game, core, set, slot string) (review_game, error) {
	g := review_game{Core: core, Set: set, Slot: slot}
	entries, e := os.ReadDir(filepath.Join(game, slot))
	if e != nil {
		return g, e
	}
	for _, entry := range entries {
		name := entry.Name()
		if entry.IsDir() || !review_file(name) {
			continue
		}
		if !strings.HasSuffix(name, ".png") {
			g.Files = append(g.Files, name)
			continue
		}
		f := review_frame{Name: name, Frame: -1}
		if n, e := frame_number(name); e == nil {
			f.Frame = n
			g.Last = max(g.Last, n)
		}
		f.W, f.H = png_size(filepath.Join(game, slot, name))
		if slot == "fail" {
			same, e := same_png(filepath.Join(game, "ref", name), filepath.Join(game, slot, name))
			f.Differs = e != nil || !same
			if f.Differs {
				g.Differ++
			}
		}
		g.Frames = append(g.Frames, f)
	}
	if slot == "fail" {
		if refs, e := os.ReadDir(filepath.Join(game, "ref")); e == nil {
			for _, entry := range refs {
				if !entry.IsDir() && review_file(entry.Name()) && strings.HasSuffix(entry.Name(), ".png") {
					g.RefFrames++
					if n, e := frame_number(entry.Name()); e == nil {
						g.RefLast = max(g.RefLast, n)
					}
				}
			}
		}
		var pngs []string
		for _, f := range g.Frames {
			pngs = append(pngs, filepath.Join(game, slot, f.Name))
		}
		video, _ := video_note(pngs)
		g.Reject = join_note(video, silence_note(filepath.Join(game, slot, audio_crc_name)))
	}
	g.Log = review_log_tail(filepath.Join(game, "log"), 4)
	_, e = os.Stat(filepath.Join(game, slot, audio_flac_name))
	g.Audio = e == nil
	if g.Audio {
		g.Levels = review_levels(game, slot)
	}
	_, e = os.Stat(filepath.Join(game, "ref", audio_flac_name))
	g.RefAudio = e == nil
	if slot == "fail" && len(g.Frames) > 0 && g.Frames[0].Frame > 0 {
		got := filepath.Join(game, slot, audio_crc_name)
		if frames, e := read_audio_crc(got); e == nil {
			last := uint64(0)
			for f := range frames {
				last = max(last, f)
			}
			g.AudioDiffer, g.AudioTotal, _ = compare_audio(filepath.Join(game, "ref", audio_crc_name), got, uint64(g.Frames[0].Frame), last)
		}
	}
	return g, nil
}

func frame_number(name string) (int, error) {
	return strconv.Atoi(strings.TrimSuffix(strings.TrimPrefix(name, "frame_"), ".png"))
}

func png_size(path string) (int, int) {
	f, e := os.Open(path)
	if e != nil {
		return 0, 0
	}
	defer f.Close()
	config, e := png.DecodeConfig(f)
	if e != nil {
		return 0, 0
	}
	return config.Width, config.Height
}

func review_log_tail(path string, n int) []string {
	f, e := os.Open(path)
	if e != nil {
		return nil
	}
	defer f.Close()
	var lines []string
	scanner := bufio.NewScanner(f)
	for scanner.Scan() {
		lines = append(lines, scanner.Text())
		if len(lines) > n {
			lines = lines[1:]
		}
	}
	return lines
}

// diff_image shows ref dimmed to gray, with the pixels that differ in fail in red
func diff_image(ref_path, fail_path string) (image.Image, error) {
	ref, e := decode_png(ref_path)
	if e != nil {
		return nil, e
	}
	got, e := decode_png(fail_path)
	if e != nil {
		return nil, e
	}
	if ref.Bounds() != got.Bounds() {
		return nil, fmt.Errorf("ref is %v, the capture is %v", ref.Bounds().Size(), got.Bounds().Size())
	}
	b := ref.Bounds()
	out := image.NewRGBA(b)
	for y := b.Min.Y; y < b.Max.Y; y++ {
		for x := b.Min.X; x < b.Max.X; x++ {
			r0, g0, b0, _ := ref.At(x, y).RGBA()
			r1, g1, b1, _ := got.At(x, y).RGBA()
			if r0 != r1 || g0 != g1 || b0 != b1 {
				out.Set(x, y, color.RGBA{255, 0, 0, 255})
				continue
			}
			gray := uint8((r0+g0+b0)/3>>8) / 2
			out.Set(x, y, color.RGBA{gray, gray, gray, 255})
		}
	}
	return out, nil
}

const review_player = `<div class="player"><button onclick="play(this)">play</button>
<input type="range" min="0" max="0" value="0" autocomplete="off" oninput="seek(this)" aria-label="frame"> <span class="at"></span><div class="screen"></div></div>`

const review_style = `<style>
:root { --bg:#fafafa; --fg:#222; --muted:#777; --line:#ddd; --card:#fff; --bad:#c0392b; --accent:#2766c4; }
@media (prefers-color-scheme: dark) { :root { --bg:#181818; --fg:#ddd; --muted:#999; --line:#333; --card:#222; --bad:#e74c3c; --accent:#6aa0ff; } }
body { background:var(--bg); color:var(--fg); font:14px/1.4 system-ui,sans-serif; margin:0 16px 80px; }
a { color:var(--accent); }
table { border-collapse:collapse; } td,th { padding:3px 10px; border-bottom:1px solid var(--line); text-align:right; }
td:first-child,th:first-child { text-align:left; }
.game { background:var(--card); border:1px solid var(--line); border-radius:6px; margin:16px 0; padding:8px 12px; }
.game h2 { font-size:16px; margin:4px 0; display:flex; gap:12px; align-items:center; flex-wrap:wrap; }
.game.excluded { opacity:.55; }
.tag { font-size:12px; padding:1px 6px; border-radius:4px; border:1px solid var(--line); }
.tag.fail { border-color:var(--bad); } .bad { color:var(--bad); }
summary { cursor:pointer; color:var(--muted); margin:4px 0; }
.frames { zoom:var(--zoom,.5); display:flex; flex-wrap:wrap; gap:6px; }
.frame { font-size:calc(11px / var(--zoom,.5)); color:var(--muted); }
.frame img { display:block; image-rendering:pixelated; height:auto; }
.frame.differs { outline:2px solid var(--bad); padding:2px; }
.trio { display:flex; gap:2px; }
.player { margin:6px 0; } .player button { min-width:70px; } .player input { width:300px; vertical-align:middle; }
.screen { zoom:calc(var(--zoom,.5) * 2); display:flex; gap:6px; } .screen img { display:block; image-rendering:pixelated; height:auto; }
.filters { display:flex; flex-wrap:wrap; gap:8px; align-items:center; } .sep { width:12px; }
.chip { color:var(--fg); text-decoration:none; padding:3px 12px; border:1px solid var(--line); border-radius:14px; background:var(--card); }
.chip.on { background:var(--accent); border-color:var(--accent); color:var(--bg); }
.wide { overflow-x:auto; } .games { font-size:13px; } .games td,.games th { white-space:nowrap; } .games td:nth-child(2),.games th:nth-child(2),.games td:nth-child(3),.games th:nth-child(3),.games th:last-child { text-align:left; }
.note { color:var(--muted); font-size:12px; }
.games td:last-child { text-align:left; white-space:normal; min-width:200px; } a.tag { text-decoration:none; }
.levels { font-size:12px; margin:4px 0 8px; } .levels td.changed { color:var(--bad); font-weight:bold; }
pre { font-size:12px; color:var(--muted); margin:4px 0; white-space:pre-wrap; }
button { font:inherit; padding:3px 12px; cursor:pointer; }
.bar { position:fixed; bottom:0; left:0; right:0; background:var(--card); border-top:1px solid var(--line); padding:10px 16px; display:flex; gap:16px; align-items:center; flex-wrap:wrap; }
</style>`

const review_script = `<script>
async function post(path, core, sets) {
	if (sets.length == 0) { alert('No game selected'); return; }
	const body = new URLSearchParams({core});
	for (const s of sets) body.append('set', s);
	const r = await fetch(path, {method:'POST', headers:{'X-Review':'1'}, body});
	const text = await r.text();
	if (!r.ok) { alert(text); location.reload(); return; }
	const left = [...document.querySelectorAll('.game[data-pending]')].filter(g => !sets.includes(g.dataset.set));
	if (path != '/reject-ref' && left.length == 0) { location.href = document.body.dataset.next || '/'; return; }
	location.reload();
}
function reject_ref(core, set) { if (confirm('Move the reference of ' + set + ' to rejected? Its next capture will be new.')) post('/reject-ref', core, [set]); }
function toggle(box) { box.closest('.game').classList.toggle('excluded', box.checked); count(); }
function selected() { return [...document.querySelectorAll('.game[data-pending]')].filter(g => !g.querySelector('.exclude').checked).map(g => g.dataset.set); }
function zoom(z) { document.documentElement.style.setProperty('--zoom', z); try { localStorage.setItem('zoom', z); } catch (e) {} }
const players = new Map(), silent_ms = 1000 / 1.2;
function player(el) {
	const game = el.closest('.game'), box = game && game.querySelector('.player');
	if (!box) return null;
	if (!players.has(box)) {
		const pairs = game.querySelector('.trio');
		const steps = [...game.querySelectorAll('.frame')].map(f => {
			const srcs = [...f.querySelectorAll('img')];
			const pair = pairs ? [srcs[0], srcs[1] || srcs[0]] : [srcs[0]];
			return {frame: Number(f.dataset.frame), imgs: pair.map(s => { const i = new Image(s.getAttribute('width'), s.getAttribute('height')); i.decoding = 'sync'; i.src = s.src; return i; }), differs: srcs.length > 1};
		});
		players.set(box, {box, steps, at: -1, timer: 0, tick: 0, want: -1, audio: [...game.querySelectorAll('audio')].pop()});
	}
	return players.get(box);
}
function ready(step) { return Promise.all(step.imgs.map(i => i.decode().catch(() => {}))); }
function show(p, at) {
	if (at == p.at) return;
	const step = p.steps[at];
	p.at = at;
	p.box.querySelector('input').value = at;
	p.box.querySelector('.at').textContent = 'frame ' + step.frame + (step.imgs.length > 1 ? ': ref · capture' + (step.differs ? '' : ', equal') : '');
	ready(step).then(() => {
		if (p.at != at) return;
		p.box.querySelector('.screen').replaceChildren(...step.imgs);
		if (at + 1 < p.steps.length) ready(p.steps[at + 1]);
	});
}
function label(p, text) { p.box.querySelector('button').textContent = text; }
function stop_silent(p) { if (p.timer) { clearInterval(p.timer); p.timer = 0; label(p, 'play'); } }
function play_silent(p) {
	if (p.timer) { stop_silent(p); return; }
	document.querySelectorAll('audio').forEach(a => a.pause());
	players.forEach(stop_silent);
	const last = p.steps.length - 1;
	show(p, p.at == last ? 0 : Math.max(p.at, 0));
	label(p, 'pause');
	p.timer = setInterval(() => { if (p.at < last) show(p, p.at + 1); if (p.at == last) stop_silent(p); }, silent_ms);
}
function play(button) {
	const p = player(button);
	if (!p.audio) play_silent(p);
	else if (p.audio.paused) p.audio.play().catch(() => {});
	else p.audio.pause();
}
function follow(p) {
	const a = p.audio;
	if (p.want >= 0 || !(a.duration > 0)) return;
	const frame = a.currentTime / a.duration * a.dataset.last + .5;
	let at = 0;
	while (at + 1 < p.steps.length && p.steps[at + 1].frame <= frame) at++;
	show(p, at);
}
function track(p) { follow(p); if (!p.audio.paused) p.tick = requestAnimationFrame(() => track(p)); }
function move_audio(p) {
	const a = p.audio;
	if (p.want < 0 || !(a.duration > 0)) return;
	a.currentTime = p.want ? Math.min(p.steps[p.want].frame / a.dataset.last, 1) * a.duration : 0;
	p.want = -1;
}
function seek(range) {
	const p = player(range), at = Number(range.value);
	show(p, at);
	if (!p.audio) return;
	p.want = at;
	p.audio.preload = 'metadata';
	move_audio(p);
}
const on_audio = {
	play(p) { players.forEach(stop_silent); label(p, 'pause'); cancelAnimationFrame(p.tick); track(p); },
	pause(p) { label(p, 'play'); },
	ended(p) { label(p, 'play'); follow(p); },
	seeked: follow,
	loadedmetadata: move_audio,
};
for (const type in on_audio) document.addEventListener(type, e => {
	const p = player(e.target);
	if (!p) return;
	if (type == 'play') p.audio = e.target;
	if (p.audio == e.target) on_audio[type](p);
}, true);
function count() { const n = document.getElementById('count'); if (n) n.textContent = selected().length; }
document.addEventListener('play', e => { document.querySelectorAll('audio').forEach(a => { if (a != e.target) a.pause(); }); }, true);
document.addEventListener('DOMContentLoaded', () => { try { const z = localStorage.getItem('zoom'); if (z) zoom(z); } catch (e) {} document.querySelectorAll('.player').forEach(b => { b.querySelector('input').max = b.closest('.game').querySelectorAll('.frame').length - 1; }); document.querySelectorAll('.exclude').forEach(b => b.closest('.game').classList.toggle('excluded', b.checked)); count(); });
</script>`

var review_core_tmpl = template.Must(template.New("core").Parse(`<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{{.Core}} review</title>` + review_style + review_script + `</head><body{{if .Next}} data-next="/core/{{.Next}}"{{end}}>
<p><a href="/">all cores</a> · <a href="/refs/{{.Core}}">references</a>{{if .Next}} · next: <a href="/core/{{.Next}}">{{.Next}}</a>{{end}}</p>
<h1>{{.Core}}</h1>
{{if not .Games}}<p>Nothing waits for review.</p>{{end}}
{{$core := .Core}}
{{range .Games}}<div class="game" id="{{.Set}}" data-pending data-set="{{.Set}}">
<h2><label><input type="checkbox" class="exclude" onchange="toggle(this)"> exclude</label>
{{.Set}} <span class="tag {{.Slot}}">{{.Slot}}{{if .Reject}} · <span class="bad">{{.Reject}}</span>{{else if eq .Slot "fail"}} · <span{{if .Differ}} class="bad"{{end}}>{{.Differ}}/{{len .Frames}} frames differ</span>{{if ne .RefFrames (len .Frames)}} · <span class="bad">ref has {{.RefFrames}} frames</span>{{end}}{{if .AudioTotal}} · <span{{if .AudioDiffer}} class="bad"{{end}}>audio {{.AudioDiffer}}/{{.AudioTotal}} frames differ</span>{{end}}{{end}}</span>
<button onclick="post('/accept','{{$core}}',['{{.Set}}'])">accept</button>
<button onclick="post('/reject','{{$core}}',['{{.Set}}'])">reject</button></h2>
{{if .Log}}<pre>{{range .Log}}{{.}}
{{end}}</pre>{{end}}
{{$g := .}}{{if .Audio}}<p class="audio">{{if and (eq .Slot "fail") .RefAudio}}ref <audio controls preload="none" data-last="{{.RefLast}}" src="/file/{{$core}}/{{.Set}}/ref/audio.flac"></audio> {{end}}capture <audio controls preload="none" data-last="{{.Last}}" src="/file/{{$core}}/{{.Set}}/{{.Slot}}/audio.flac"></audio></p>
{{if .Levels}}<table class="levels"><tr><th></th><th>loudness</th><th>peak</th><th>audible</th><th>saturation</th></tr>
{{range .Levels}}<tr><td>{{.Name}}</td><td{{if .Changed}} class="changed"{{end}}>{{.Loudness}}</td><td>{{.Peak}}</td><td>{{.Audible}}</td><td{{if .Clipped}} class="changed"{{end}}>{{.SndPeak}}</td></tr>
{{end}}</table>{{end}}{{end}}
{{if .Frames}}` + review_player + `{{end}}
{{if .VideoPass}}<details><summary>video matches ref: {{len .Frames}} frames</summary>{{end}}
<div class="frames">{{range .Frames}}{{if .Differs}}<div class="frame differs" data-frame="{{.Frame}}"><div class="trio">
<a href="/file/{{$core}}/{{$g.Set}}/ref/{{.Name}}" target="_blank"><img loading="lazy" width="{{.W}}" height="{{.H}}" src="/file/{{$core}}/{{$g.Set}}/ref/{{.Name}}" title="ref"></a>
<a href="/file/{{$core}}/{{$g.Set}}/fail/{{.Name}}" target="_blank"><img loading="lazy" width="{{.W}}" height="{{.H}}" src="/file/{{$core}}/{{$g.Set}}/fail/{{.Name}}" title="capture"></a>
<a href="/diff/{{$core}}/{{$g.Set}}/{{.Name}}" target="_blank"><img loading="lazy" width="{{.W}}" height="{{.H}}" src="/diff/{{$core}}/{{$g.Set}}/{{.Name}}" title="differences"></a></div>
{{.Frame}}: ref · capture · differences</div>
{{else}}<div class="frame" data-frame="{{.Frame}}"><a href="/file/{{$core}}/{{$g.Set}}/{{$g.Slot}}/{{.Name}}" target="_blank"><img loading="lazy" width="{{.W}}" height="{{.H}}" src="/file/{{$core}}/{{$g.Set}}/{{$g.Slot}}/{{.Name}}"></a>{{.Frame}}</div>
{{end}}{{end}}</div>{{if .VideoPass}}</details>{{end}}
{{if .Files}}<p>{{range .Files}}<a href="/file/{{$core}}/{{$g.Set}}/{{$g.Slot}}/{{.}}" target="_blank">{{.}}</a> {{end}}</p>{{end}}
</div>{{end}}
{{if .Errors}}<h2>Errors</h2>{{range .Errors}}{{$g := .}}<p id="error-{{.Set}}">{{.Set}}: {{range .Files}}<a href="/file/{{$core}}/{{$g.Set}}/error/{{.}}" target="_blank">{{.}}</a> {{end}}</p>{{end}}{{end}}
{{if .Rejected}}<h2 id="rejected">Rejected</h2><p>{{range .Rejected}}{{.Set}} ({{len .Frames}} frames) {{end}}</p>{{end}}
{{if .Games}}<div class="bar"><button onclick="post('/accept','{{.Core}}',selected())">accept <span id="count"></span> games not excluded</button>
<span>Games not excluded become the reference. When no game is left, the next core opens.</span>
<span>zoom <button onclick="zoom(.5)">½×</button><button onclick="zoom(1)">1×</button><button onclick="zoom(2)">2×</button></span></div>{{end}}
</body></html>`))

var review_refs_tmpl = template.Must(template.New("refs").Parse(`<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{{.Core}} references</title>` + review_style + review_script + `</head><body>
<p><a href="/">all cores</a> · <a href="/core/{{.Core}}">pending review</a></p>
<h1>{{.Core}} references</h1>
{{if not .Refs}}<p>No game has a reference.</p>{{else}}<p class="note">saturation: total time in the replay with the mixer clipping. A dash means that the capture is older than this measurement.</p>{{end}}
{{$core := .Core}}
{{range .Refs}}{{$g := .}}<div class="game" id="{{.Set}}" data-set="{{.Set}}">
<h2>{{.Set}} <span class="tag">{{len .Frames}} frames</span>
{{if .Pending}}<span class="tag {{.Pending}}">has {{.Pending}} frames: <a href="/core/{{$core}}">review them first</a></span>
{{else}}<button onclick="reject_ref('{{$core}}','{{.Set}}')">reject reference</button>{{end}}</h2>
{{if .Log}}<pre>{{range .Log}}{{.}}
{{end}}</pre>{{end}}
{{if .Audio}}<p class="audio">ref <audio controls preload="none" data-last="{{.Last}}" src="/file/{{$core}}/{{.Set}}/ref/audio.flac"></audio></p>
{{if .Levels}}<table class="levels"><tr><th></th><th>loudness</th><th>peak</th><th>audible</th><th>saturation</th></tr>
{{range .Levels}}<tr><td>{{.Name}}</td><td>{{.Loudness}}</td><td>{{.Peak}}</td><td>{{.Audible}}</td><td{{if .Clipped}} class="changed"{{end}}>{{.SndPeak}}</td></tr>
{{end}}</table>{{end}}{{end}}
{{if .Frames}}` + review_player + `{{end}}
<div class="frames">{{range .Frames}}<div class="frame" data-frame="{{.Frame}}"><a href="/file/{{$core}}/{{$g.Set}}/ref/{{.Name}}" target="_blank"><img loading="lazy" width="{{.W}}" height="{{.H}}" src="/file/{{$core}}/{{$g.Set}}/ref/{{.Name}}"></a>{{.Frame}}</div>
{{end}}</div>
</div>{{end}}
<div class="bar"><span>A rejected reference moves to rejected/ and the next capture of the game is new.</span>
<span>zoom <button onclick="zoom(.5)">½×</button><button onclick="zoom(1)">1×</button><button onclick="zoom(2)">2×</button></span></div>
</body></html>`))

func safeComponent(value string) bool {
	return value != "" && !strings.ContainsAny(value, "/\\") && value != "." && value != ".."
}
