/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */
package regression

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestGiteaReportCreateResumeAndCompletion(t *testing.T) {
	commit := strings.Repeat("a", 40)
	body, state := "", "open"
	creates, updates := 0, 0
	scanned_second := false
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "token secret" {
			t.Error("missing authentication")
			w.WriteHeader(401)
			return
		}
		switch {
		case r.URL.Path == "/api/v1/repos/jotego/jtcores":
			fmt.Fprint(w, `{"full_name":"jotego/jtcores","private":true}`)
		case r.Method == "GET" && r.URL.Path == "/api/v1/repos/jotego/jtcores/labels":
			fmt.Fprint(w, `[{"id":7,"name":"regression"}]`)
		case r.Method == "GET":
			if body == "" {
				fmt.Fprint(w, `[]`)
			} else if r.URL.Query().Get("page") == "1" {
				fmt.Fprint(w, `[{"number":9,"body":"unrelated"}]`)
			} else {
				scanned_second = true
				json.NewEncoder(w).Encode([]gitea_issue{{Number: 42, Body: body}})
			}
		case r.Method == "POST":
			creates++
			var data map[string]any
			json.NewDecoder(r.Body).Decode(&data)
			body = data["body"].(string)
			if data["state"] != nil {
				state = data["state"].(string)
			}
			fmt.Fprint(w, `{"number":42}`)
		case r.Method == "PATCH" && r.URL.Path == "/api/v1/repos/jotego/jtcores/issues/42":
			updates++
			var data map[string]any
			json.NewDecoder(r.Body).Decode(&data)
			body = data["body"].(string)
			if data["state"] != nil {
				state = data["state"].(string)
			}
			fmt.Fprint(w, `{"number":42}`)
		default:
			t.Errorf("unexpected request %s %s", r.Method, r.URL)
			w.WriteHeader(500)
		}
	}))
	defer server.Close()
	p := GiteaPublisher{Server: server.URL, Repository: "jotego/jtcores", Token: "secret"}
	if err := p.Preflight(BuildIdentity{}); err != nil {
		t.Fatal(err)
	}
	summary := Summary{RunID: commit, Build: BuildIdentity{SHA: commit}, Status: "preparing", Coverage: map[string]int{}}
	link, err := p.Publish(summary, "")
	if err != nil {
		t.Fatal(err)
	}
	summary.Status = "interrupted"
	resumed, err := p.Publish(summary, "")
	if err != nil {
		t.Fatal(err)
	}
	if resumed != link || !strings.Contains(body, "interrupted") || !scanned_second {
		t.Fatal("lost receipt did not find/update existing issue across pages")
	}
	if state != "open" {
		t.Fatal("unfinished regression closed its report")
	}
	summary.Status = "complete"
	summary.Coverage["pass"] = 1
	summary.Games = []GameResult{{Core: "gng", Setname: "gng", Outcome: Pass}}
	if _, err = p.Publish(summary, link); err != nil {
		t.Fatal(err)
	}
	if creates != 1 || updates != 2 || !strings.Contains(body, "**complete**") || !strings.Contains(body, "| pass | 1 |") {
		t.Fatal("completion was not published to the original issue")
	}
	if state != "closed" {
		t.Fatal("clean regression left its report open")
	}
	if _, err = p.Publish(summary, "https://other.invalid/jotego/jtcores/issues/42"); err == nil {
		t.Fatal("foreign report destination accepted")
	}
}

func TestGiteaRejectsPublicRepoAndHTTPFailures(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == "GET" {
			fmt.Fprint(w, `{"full_name":"jotego/jtcores","private":false}`)
		} else {
			w.WriteHeader(403)
			fmt.Fprint(w, "private server diagnostic or secret")
		}
	}))
	defer server.Close()
	p := GiteaPublisher{Server: server.URL, Repository: "jotego/jtcores", Token: "secret"}
	if err := p.Preflight(BuildIdentity{}); err == nil {
		t.Fatal("public report destination allowed")
	}
	_, err := p.Publish(Summary{RunID: strings.Repeat("b", 40)}, server.URL+"/jotego/jtcores/issues/1")
	if err == nil || !strings.Contains(err.Error(), "403") || strings.Contains(err.Error(), "secret") {
		t.Fatal("unsafe or missing API error")
	}
}

func TestGiteaReportLabelAndState(t *testing.T) {
	pass := GameResult{Core: "gng", Setname: "gng", Outcome: Pass}
	fail := GameResult{Core: "gng", Setname: "makaimur", Outcome: Fail}
	peaks := []uint32{0, 75}
	level := pass
	level.Audio, level.SndPeak = &game_audio{LUFS: -23.5, Peak: -6, GameVol: 0x80}, &peaks[0]
	quiet := pass
	quiet.Audio, quiet.SndPeak = &game_audio{LUFS: -30, Peak: -12, GameVol: 0x80}, &peaks[0]
	maxed := pass
	maxed.Audio, maxed.SndPeak = &game_audio{LUFS: -27.5, Peak: -1.9, GameVol: 0xFF}, &peaks[0]
	saturated := pass
	saturated.Audio, saturated.SndPeak = &game_audio{LUFS: -23, Peak: -1, GameVol: 0x80}, &peaks[1]
	pop := level
	pop_level := -12.6
	pop.StartPop = &pop_level
	tests := []struct {
		name, labels, status string
		games                []GameResult
		label                int
		closed, creates      bool
	}{
		{"clean", `[{"id":3,"name":"not planned"},{"id":7,"name":"regression"}]`, "complete", []GameResult{pass}, 7, true, false},
		{"missing label", `[{"id":3,"name":"not planned"}]`, "complete", []GameResult{pass}, 8, true, true},
		{"good volume", `[{"id":7,"name":"regression"}]`, "complete", []GameResult{level}, 7, true, false},
		{"volume advice", `[{"id":7,"name":"regression"}]`, "complete", []GameResult{level, quiet}, 7, false, false},
		{"volume at its limit", `[{"id":7,"name":"regression"}]`, "complete", []GameResult{level, maxed}, 7, false, false},
		{"mixer saturation", `[{"id":7,"name":"regression"}]`, "complete", []GameResult{level, saturated}, 7, false, false},
		{"start-up pop", `[{"id":7,"name":"regression"}]`, "complete", []GameResult{level, pop}, 7, true, false},
		{"failure", `[{"id":7,"name":"regression"}]`, "complete", []GameResult{pass, fail}, 7, false, false},
		{"incomplete", `[{"id":7,"name":"regression"}]`, "incomplete", []GameResult{pass}, 7, false, false},
		{"empty", `[{"id":7,"name":"regression"}]`, "complete", nil, 7, false, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var issue struct {
				Labels []int `json:"labels"`
				Closed bool  `json:"closed"`
			}
			created := false
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				path := strings.TrimPrefix(r.URL.Path, "/api/v1/repos/jotego/jtcores")
				switch {
				case r.Method == "GET" && path == "/labels" && r.URL.Query().Get("page") == "1":
					fmt.Fprint(w, test.labels)
				case r.Method == "GET":
					fmt.Fprint(w, `[]`)
				case r.Method == "POST" && path == "/labels":
					created = true
					fmt.Fprint(w, `{"id":8,"name":"regression"}`)
				case r.Method == "POST" && path == "/issues":
					json.NewDecoder(r.Body).Decode(&issue)
					fmt.Fprint(w, `{"number":42}`)
				default:
					t.Errorf("unexpected request %s %s", r.Method, r.URL)
					w.WriteHeader(500)
				}
			}))
			defer server.Close()
			summary := Summary{RunID: strings.Repeat("c", 40), Status: test.status, Games: test.games, Coverage: map[string]int{}}
			for _, game := range test.games {
				summary.Coverage[string(game.Outcome)]++
			}
			p := GiteaPublisher{Server: server.URL, Repository: "jotego/jtcores", Token: "secret"}
			if _, err := p.Publish(summary, ""); err != nil {
				t.Fatal(err)
			}
			if len(issue.Labels) != 1 || issue.Labels[0] != test.label || issue.Closed != test.closed || created != test.creates {
				t.Fatalf("got labels %v, closed %v, label created %v", issue.Labels, issue.Closed, created)
			}
		})
	}
}
