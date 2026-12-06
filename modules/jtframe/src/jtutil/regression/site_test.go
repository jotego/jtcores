/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 6-12-2026 */

package regression

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestLoadSiteMissingFileGivesDefaults(t *testing.T) {
	path := filepath.Join(t.TempDir(), "regression.yaml")
	site, e := LoadSite(path)
	if e != nil {
		t.Fatal(e)
	}
	want := DefaultSite()
	want.Path = path
	if len(site.Boards) != 0 || site.SSHUser != want.SSHUser || site.MAMEPath != want.MAMEPath || site.Workflow != want.Workflow || site.Repository != "" {
		t.Fatalf("got %+v, want %+v", site, want)
	}
}

func TestLoadSiteKeysOverrideDefaults(t *testing.T) {
	path := filepath.Join(t.TempDir(), "regression.yaml")
	e := os.WriteFile(path, []byte("boards: [board1.local, board2.local]\nssh_user: admin\nrepository: owner/repo\n"), 0644)
	if e != nil {
		t.Fatal(e)
	}
	site, e := LoadSite(path)
	if e != nil {
		t.Fatal(e)
	}
	if strings.Join(site.Boards, ",") != "board1.local,board2.local" || site.SSHUser != "admin" || site.Repository != "owner/repo" {
		t.Fatalf("keys not read: %+v", site)
	}
	if site.MAMEPath != DefaultSite().MAMEPath || site.Workflow != DefaultSite().Workflow {
		t.Fatalf("missing keys did not take the defaults: %+v", site)
	}
	repo, e := site.repository(context.Background(), t.TempDir())
	if e != nil || repo != "owner/repo" {
		t.Fatalf("repository %q, %v", repo, e)
	}
}

func TestLoadSiteRejectsUnknownKeys(t *testing.T) {
	path := filepath.Join(t.TempDir(), "regression.yaml")
	if e := os.WriteFile(path, []byte("board: [board1.local]\n"), 0644); e != nil {
		t.Fatal(e)
	}
	if _, e := LoadSite(path); e == nil || !strings.Contains(e.Error(), path) {
		t.Fatalf("expected an error naming %s, got %v", path, e)
	}
}

func TestRunWithoutBoardsNamesTheFile(t *testing.T) {
	site := Site{Path: "/lab/regression.yaml"}
	e := Run(context.Background(), Options{Cores: []string{"gng"}, PublishTo: "none", Site: site})
	if e == nil || !strings.Contains(e.Error(), "/lab/regression.yaml") || !strings.Contains(e.Error(), "boards") {
		t.Fatalf("expected an error naming the file and key, got %v", e)
	}
}

func TestSiteRepositoryWithoutGh(t *testing.T) {
	t.Setenv("PATH", t.TempDir())
	site := Site{Path: "/lab/regression.yaml"}
	if _, e := site.repository(context.Background(), t.TempDir()); e == nil || !strings.Contains(e.Error(), "repository") {
		t.Fatalf("expected a repository error, got %v", e)
	}
}

func TestSiteMamePathIsOptional(t *testing.T) {
	path := filepath.Join(t.TempDir(), "regression.yaml")
	if e := os.WriteFile(path, []byte("boards: [board1.local]\n"), 0644); e != nil {
		t.Fatal(e)
	}
	site, e := LoadSite(path)
	if e != nil || site.MAMEPath != "" {
		t.Fatalf("mame_path %q, %v: a missing key must skip the mount check", site.MAMEPath, e)
	}
}

func TestNeedsGithub(t *testing.T) {
	cases := []struct {
		opts Options
		want bool
	}{
		{Options{Poll: true, PublishTo: "gitea"}, true},
		{Options{Commit: "HEAD", PublishTo: "github"}, true},
		{Options{Commit: "HEAD", PublishTo: "gitea"}, false},
		{Options{Commit: "HEAD", PublishTo: "none"}, false},
		{Options{Cores: []string{"gng"}, PublishTo: "github"}, false},
	}
	for _, c := range cases {
		if got := c.opts.needs_github(); got != c.want {
			t.Errorf("%+v: got %v, want %v", c.opts, got, c.want)
		}
	}
}

func TestRunChecksRepositoryFirst(t *testing.T) {
	t.Setenv("PATH", t.TempDir())
	root := filepath.Join(t.TempDir(), "regression")
	opts := Options{Commit: "HEAD", PublishTo: "github", Boards: []string{"board1.local"}, Root: root,
		Site: Site{Path: "/lab/regression.yaml"}}
	e := Run(context.Background(), opts)
	if e == nil || !strings.Contains(e.Error(), "repository") {
		t.Fatalf("expected a repository error before the run, got %v", e)
	}
	if entries, _ := os.ReadDir(filepath.Join(root, "log")); len(entries) > 1 {
		t.Fatalf("the run started before the repository check: %v", entries)
	}
}
