/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"fmt"
	"html/template"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"sort"
	"strings"
	"sync"
	"time"
)

var (
	review_kinds  = []string{"new", "fail", "error", "rejected", "ref", "volume", "saturation", "pop"}
	review_groups = []review_group{
		{"to review", []string{"new", "fail", "error"}},
		{"audio problems", []string{"volume", "saturation", "pop"}},
	}
	progress_cache sync.Map
)

type review_group struct {
	name  string
	kinds []string
}

type review_core struct {
	Name  string
	Count map[string]int
}

type review_row struct {
	Core, Set     string
	Marks         map[string]bool
	Audio         *game_audio
	SndPeak       *uint32
	StartPop      *float64
	Advice        *volume_advice
	Exception     *game_exception
	Message       string
	Run, AudioRun string
}

type review_link struct {
	Name, URL string
	Count     int
	On        bool
}

type index_page struct {
	Kinds           []string
	Groups, Filters []review_link
	Core            string
	AllCores, Clear string
	Cores           []review_core
	Rows            []review_row
	Filtered        bool
}

type cached_progress struct {
	modified time.Time
	size     int64
	progress *progress
}

type named_progress struct {
	*progress
	name string
}

func serve_index(root string, w http.ResponseWriter, r *http.Request) {
	query := r.URL.Query()
	core := query.Get("core")
	if core != "" && !review_name(core) {
		http.NotFound(w, r)
		return
	}
	rows, e := review_rows(root)
	if e != nil {
		http.Error(w, e.Error(), http.StatusInternalServerError)
		return
	}
	add_run_data(root, rows)
	review_render(w, review_index, make_index(rows, core, query["show"]))
}

func review_rows(root string) ([]review_row, error) {
	if !is_dir(root) {
		return nil, fmt.Errorf("%s is not a folder", root)
	}
	var rows []review_row
	for _, core := range review_dirs(root) {
		for _, set := range review_dirs(filepath.Join(root, core)) {
			game := filepath.Join(root, core, set)
			row := review_row{Core: core, Set: set, Marks: map[string]bool{}}
			if slot := pending_slot(game); slot != "" {
				row.Marks[slot] = true
			}
			for _, slot := range []string{"error", "rejected", "ref"} {
				if is_dir(filepath.Join(game, slot)) {
					row.Marks[slot] = true
				}
			}
			if len(row.Marks) > 0 {
				rows = append(rows, row)
			}
		}
	}
	return rows, nil
}

func add_run_data(root string, rows []review_row) {
	runs := read_runs(root)
	for i := range rows {
		row := &rows[i]
		key := row.Core + "/" + row.Set
		for _, run := range runs {
			game := run.Games[key]
			if game == nil || game.Result == Pending {
				continue
			}
			if row.Run == "" {
				row.Run, row.Message = run.name, game.Message
			}
			if game.Audio == nil && game.SndPeak == nil {
				continue
			}
			row.set_audio(game, run.name)
			break
		}
	}
}

func read_runs(root string) []named_progress {
	paths, _ := filepath.Glob(filepath.Join(root, "log", "*.json"))
	var runs []named_progress
	for _, path := range paths {
		info, e := os.Stat(path)
		if e != nil {
			continue
		}
		cached, ok := progress_cache.Load(path)
		if !ok || !cached.(cached_progress).modified.Equal(info.ModTime()) || cached.(cached_progress).size != info.Size() {
			p, e := read_progress(path)
			if e != nil {
				continue
			}
			cached = cached_progress{info.ModTime(), info.Size(), p}
			progress_cache.Store(path, cached)
		}
		runs = append(runs, named_progress{cached.(cached_progress).progress, strings.TrimSuffix(filepath.Base(path), ".json")})
	}
	sort.SliceStable(runs, func(i, k int) bool { return runs[i].Updated.After(runs[k].Updated) })
	return runs
}

func (row *review_row) set_audio(game *progress_game, run string) {
	row.Audio, row.SndPeak, row.StartPop, row.AudioRun = game.Audio, game.SndPeak, game.StartPop, run
	row.Exception = game.Exception
	if advice := advise_volume([]GameResult{{Core: row.Core, Setname: row.Set, Audio: game.Audio, SndPeak: game.SndPeak, Exception: game.Exception}}); len(advice) > 0 {
		row.Advice = &advice[0]
		row.Marks["volume"] = true
	}
	if !game.Exception.allows(game.SndPeak) {
		row.Marks["saturation"] = true
	}
	if game.StartPop != nil {
		row.Marks["pop"] = true
	}
}

func make_index(rows []review_row, core string, show []string) index_page {
	show = slices.DeleteFunc(slices.Clone(show), func(kind string) bool { return !slices.Contains(review_kinds, kind) })
	page := index_page{Kinds: review_kinds, Core: core, AllCores: index_url("", show), Clear: index_url("", nil), Filtered: core != "" || len(show) > 0}
	if core != "" {
		rows = slices.DeleteFunc(slices.Clone(rows), func(row review_row) bool { return row.Core != core })
	}
	for _, group := range review_groups {
		page.Groups = append(page.Groups, review_link{group.name, index_url(core, group.kinds), count_rows(rows, group.kinds), same_kinds(show, group.kinds)})
	}
	for _, kind := range review_kinds {
		on := slices.Contains(show, kind)
		toggled := slices.DeleteFunc(slices.Clone(show), func(k string) bool { return k == kind })
		if !on {
			toggled = append(toggled, kind)
		}
		page.Filters = append(page.Filters, review_link{kind, index_url(core, toggled), count_rows(rows, []string{kind}), on})
	}
	if len(show) > 0 {
		rows = slices.DeleteFunc(slices.Clone(rows), func(row review_row) bool { return !row.has_any(show) })
	}
	page.Cores = review_cores(rows)
	if page.Filtered {
		page.Rows = rows
	}
	return page
}

func index_url(core string, show []string) string {
	query := url.Values{}
	if core != "" {
		query.Set("core", core)
	}
	for _, kind := range review_kinds {
		if slices.Contains(show, kind) {
			query.Add("show", kind)
		}
	}
	if len(query) == 0 {
		return "/"
	}
	return "/?" + query.Encode()
}

func count_rows(rows []review_row, kinds []string) int {
	n := 0
	for _, row := range rows {
		if row.has_any(kinds) {
			n++
		}
	}
	return n
}

func (row review_row) has_any(kinds []string) bool {
	return slices.ContainsFunc(kinds, func(kind string) bool { return row.Marks[kind] })
}

func same_kinds(a, b []string) bool {
	return index_url("", a) == index_url("", b)
}

func review_cores(rows []review_row) []review_core {
	var cores []review_core
	for _, row := range rows {
		if len(cores) == 0 || cores[len(cores)-1].Name != row.Core {
			cores = append(cores, review_core{row.Core, map[string]int{}})
		}
		for kind := range row.Marks {
			cores[len(cores)-1].Count[kind]++
		}
	}
	return cores
}

func (c review_core) Link(kind string) string {
	if kind == "ref" {
		return "/refs/" + c.Name
	}
	return index_url(c.Name, []string{kind})
}

func (row review_row) Slots() []review_link {
	var links []review_link
	for _, kind := range []string{"new", "fail", "error", "rejected", "ref"} {
		if !row.Marks[kind] {
			continue
		}
		link := "/core/" + row.Core + "#" + row.Set
		switch kind {
		case "error":
			link = "/core/" + row.Core + "#error-" + row.Set
		case "rejected":
			link = "/core/" + row.Core + "#rejected"
		case "ref":
			link = "/refs/" + row.Core + "#" + row.Set
		}
		links = append(links, review_link{Name: kind, URL: link})
	}
	return links
}

func (row review_row) Note() string {
	if row.has_any([]string{"new", "fail", "error"}) {
		return row.Message
	}
	return ""
}

func (row review_row) GameVol() string {
	if row.Audio == nil {
		return ""
	}
	vol := row.Audio.GameVol
	if vol == 0 {
		vol = unity_game_vol
	}
	return fmt.Sprintf("0x%02X", vol)
}

func (row review_row) Suggestion() string {
	if row.Advice == nil {
		return ""
	}
	if row.Advice.suggest == row.Advice.audio.GameVol {
		return row.Advice.result()
	}
	return fmt.Sprintf("0x%02X: %s", row.Advice.suggest, row.Advice.result())
}

func (row review_row) Saturation() string {
	if row.SndPeak == nil {
		return ""
	}
	return saturation_time(*row.SndPeak)
}

func (row review_row) Pop() string {
	if row.StartPop == nil {
		return ""
	}
	return fmt.Sprintf("%.1f", *row.StartPop)
}

var review_index = template.Must(template.New("index").Parse(`<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Regression review</title>` + review_style + `</head><body>
<h1>Regression review</h1>
<p class="filters">{{range .Groups}}<a class="chip{{if .On}} on{{end}}" href="{{.URL}}">{{.Name}} <b>{{.Count}}</b></a>{{end}}
<span class="sep"></span>{{range .Filters}}<a class="chip{{if .On}} on{{end}}" href="{{.URL}}">{{.Name}} <b>{{.Count}}</b></a>{{end}}
{{if .Core}}<span class="sep"></span><a class="chip on" href="{{.AllCores}}" title="Show every core">{{.Core}} ×</a>{{end}}
{{if .Filtered}}<a href="{{.Clear}}">clear</a>{{end}}</p>
{{if .Filtered}}<h2>{{len .Rows}} games</h2>
{{if .Rows}}<div class="wide"><table class="games"><tr><th>game</th><th>core</th><th>captures</th><th>LUFS</th><th>peak dBFS</th><th>game_vol</th><th title="Suggested game_vol and the level it gives">volume advice</th><th>saturation</th><th title="Sound in the first 100 ms after reset, dBFS">start-up pop</th><th>audio from</th><th>message</th></tr>
{{range .Rows}}<tr><td>{{.Set}}</td><td><a href="/core/{{.Core}}">{{.Core}}</a></td><td>{{range .Slots}}<a class="tag {{.Name}}" href="{{.URL}}">{{.Name}}</a> {{end}}</td>
<td{{if .Marks.volume}} class="bad"{{end}}>{{with .Audio}}{{printf "%.1f" .LUFS}}{{end}}</td><td>{{with .Audio}}{{printf "%.1f" .Peak}}{{end}}</td><td>{{.GameVol}}</td><td>{{.Suggestion}}</td>
<td{{if .Marks.saturation}} class="bad"{{end}}>{{.Saturation}}</td><td{{if .Marks.pop}} class="bad"{{end}}>{{.Pop}}</td><td>{{.AudioRun}}</td><td>{{.Note}}</td></tr>
{{end}}</table></div>
<p class="note">saturation: total time in the replay with the mixer clipping. The sound is distorted there.</p>{{end}}<h2>Cores</h2>{{end}}
<div class="wide"><table><tr><th>core</th>{{range .Kinds}}<th>{{.}}</th>{{end}}</tr>
{{$kinds := .Kinds}}{{range $c := .Cores}}<tr><td><a href="/core/{{$c.Name}}">{{$c.Name}}</a></td>{{range $kind := $kinds}}<td>{{with index $c.Count $kind}}<a href="{{$c.Link $kind}}">{{.}}</a>{{end}}</td>{{end}}</tr>
{{end}}</table></div>
</body></html>`))
