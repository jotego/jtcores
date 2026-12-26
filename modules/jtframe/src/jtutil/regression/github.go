/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"strings"
	"time"
)

type GitHubPublisher struct {
	Repository string // owner/name
	Timeout    time.Duration
	TempDir    string
}

func (p GitHubPublisher) Preflight(build BuildIdentity) error {
	if _, e := exec.LookPath("gh"); e != nil {
		return fmt.Errorf("GitHub CLI gh is not installed or not on PATH")
	}
	if _, e := p.run("auth", "status", "--hostname", "github.com"); e != nil {
		return fmt.Errorf("GitHub authentication failed: %w", e)
	}
	out, e := p.run("repo", "view", p.Repository, "--json", "nameWithOwner")
	if e != nil {
		return fmt.Errorf("GitHub repository %s is inaccessible: %w", p.Repository, e)
	}
	var repo struct {
		Name string `json:"nameWithOwner"`
	}
	if e = json.Unmarshal([]byte(out), &repo); e != nil || repo.Name != p.Repository {
		return fmt.Errorf("GitHub repository identity did not resolve to %s", p.Repository)
	}
	if build.Ref == "" {
		return fmt.Errorf("master build is missing its tested ref")
	}
	return nil
}

func (p GitHubPublisher) Publish(summary Summary) (string, map[string]any, error) {
	if !valid_commit(summary.RunID) {
		return "", nil, fmt.Errorf("the run ID must be a full commit SHA")
	}
	marker := "<!-- jtutil-regression:" + summary.RunID + " -->"
	body := format_github_summary(summary, marker)
	issues, e := p.run("issue", "list", "--repo", p.Repository, "--state", "all", "--limit", "1000", "--search", marker, "--json", "number,title,body,url")
	if e != nil {
		return "", nil, e
	}
	var found []struct {
		Number int    `json:"number"`
		Body   string `json:"body"`
		URL    string `json:"url"`
	}
	if e = json.Unmarshal([]byte(issues), &found); e != nil {
		return "", nil, e
	}
	for _, issue := range found {
		if strings.Contains(issue.Body, marker) {
			return issue.URL, map[string]any{"status": "published", "type": "issue", "number": issue.Number, "url": issue.URL, "marker": marker}, nil
		}
	}
	body_file, e := write_body_file(p.TempDir, summary.RunID, body)
	if e != nil {
		return "", nil, e
	}
	defer os.Remove(body_file)
	out, e := p.run("issue", "create", "--repo", p.Repository, "--title", "MiSTer regression: "+summary.RunID[:12], "--body-file", body_file)
	if e != nil {
		return "", nil, e
	}
	url := parse_last_url(out)
	return url, map[string]any{"status": "published", "type": "issue", "url": url, "marker": marker}, nil
}

func (p GitHubPublisher) run(args ...string) (string, error) {
	limit := p.Timeout
	if limit <= 0 {
		limit = 30 * time.Second
	}
	ctx, cancel := context.WithTimeout(context.Background(), limit)
	defer cancel()
	cmd := exec.CommandContext(ctx, "gh", args...)
	var out bytes.Buffer
	cmd.Stdout = &out
	cmd.Stderr = &out
	e := cmd.Run()
	if ctx.Err() == context.DeadlineExceeded {
		return out.String(), fmt.Errorf("gh %s timed out", args[0])
	}
	if e != nil {
		return out.String(), fmt.Errorf("gh %s: %w: %s", args[0], e, strings.TrimSpace(out.String()))
	}
	return out.String(), nil
}

func write_body_file(temp_dir, run_id, body string) (string, error) {
	if strings.ContainsAny(run_id, `/\\`) || run_id == "" {
		return "", fmt.Errorf("unsafe run id")
	}
	dir := temp_dir
	if dir == "" {
		return "", fmt.Errorf("GitHub publication temp directory must be inside regression storage")
	}
	if e := os.MkdirAll(dir, 0700); e != nil {
		return "", e
	}
	f, e := os.CreateTemp(dir, run_id+"-*.md")
	if e != nil {
		return "", e
	}
	if _, e = f.WriteString(body); e != nil {
		f.Close()
		os.Remove(f.Name())
		return "", e
	}
	if e = f.Close(); e != nil {
		os.Remove(f.Name())
		return "", e
	}
	return f.Name(), nil
}

func parse_last_url(output string) string {
	for field := range strings.FieldsSeq(output) {
		if strings.HasPrefix(field, "https://github.com/") {
			return strings.TrimRight(field, ".,")
		}
	}
	return ""
}

func format_github_summary(summary Summary, marker string) string {
	var b strings.Builder
	fmt.Fprintf(&b, "# MiSTer video regression\n\n%s\n\n", marker)
	fmt.Fprintf(&b, "RBF source commit: `%s`.\n\n", summary.Build.SHA)
	fmt.Fprintf(&b, "Duration: %s. Status: **%s**.\n\n", summary.Duration.Round(time.Second), summary.Status)
	fmt.Fprintln(&b, "## Coverage")
	fmt.Fprintln(&b)
	fmt.Fprintln(&b, "| Outcome | Games |\n|---|---:|")
	for _, outcome := range []Outcome{Pass, New, Fail, Error, Pending} {
		if count := summary.Coverage[string(outcome)]; count > 0 {
			fmt.Fprintf(&b, "| %s | %d |\n", outcome, count)
		}
	}
	attention := 0
	for _, game := range summary.Games {
		if game.Outcome == New || game.Outcome == Fail || game.Outcome == Error {
			attention++
		}
	}
	fmt.Fprintln(&b)
	if attention == 0 {
		fmt.Fprintln(&b, "No new, failed or errored captures.")
	} else {
		fmt.Fprintln(&b, "## Games requiring attention")
		fmt.Fprintln(&b)
		for _, game := range summary.Games {
			if game.Outcome == New || game.Outcome == Fail || game.Outcome == Error {
				fmt.Fprintf(&b, "- `%s/%s` — **%s** at %s: %s.\n", game.Core, game.Setname, game.Outcome, game.Stage, game.Message)
			}
		}
	}
	format_volume_advice(&b, advise_volume(summary.Games))
	format_mixer_peaks(&b, summary.Games)
	format_start_pops(&b, summary.Games)
	fmt.Fprintf(&b, "\nCaptures and execution records are retained under `$JOTEGO/regression` (run `%s`).\n", summary.RunID)
	return b.String()
}

func valid_commit(commit string) bool {
	if len(commit) != 40 {
		return false
	}
	for _, c := range commit {
		if !(c >= '0' && c <= '9' || c >= 'a' && c <= 'f') {
			return false
		}
	}
	return true
}
