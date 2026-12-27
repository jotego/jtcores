/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 6-12-2026 */

package regression

// Laboratory configuration: $JOTEGO/regression.yaml. The board names and
// anything else specific to one lab live there, never in the repository.

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"strings"

	"gopkg.in/yaml.v2"
)

// Site holds the lab values of a regression run. Missing keys take the
// defaults of DefaultSite, except boards, which has none
type Site struct {
	Path       string   `yaml:"-"`
	Boards     []string `yaml:"boards"`     // MiSTer host names
	SSHUser    string   `yaml:"ssh_user"`   // login on the boards
	MAMEPath   string   `yaml:"mame_path"`  // network ROM mount on the boards, checked after a reboot; blank skips the check
	Repository string   `yaml:"repository"` // GitHub owner/name of the builds and reports
	Workflow   string   `yaml:"workflow"`   // GitHub workflow that makes the builds
}

// DefaultSite holds generic MiSTer values. The repository is left blank: it
// then comes from the gh default repository of the working tree. No mount
// check is made unless mame_path is set
func DefaultSite() Site {
	return Site{SSHUser: "root", Workflow: "compile-all.yaml"}
}

// LoadSite reads the lab file. A missing file gives the defaults
func LoadSite(path string) (Site, error) {
	site := DefaultSite()
	site.Path = path
	data, e := os.ReadFile(path)
	if os.IsNotExist(e) {
		return site, nil
	}
	if e != nil {
		return site, e
	}
	if e = yaml.UnmarshalStrict(data, &site); e != nil {
		return site, fmt.Errorf("%s: %w", path, e)
	}
	defaults := DefaultSite()
	for _, each := range []struct {
		value *string
		def   string
	}{
		{&site.SSHUser, defaults.SSHUser}, {&site.Workflow, defaults.Workflow},
	} {
		if *each.value == "" {
			*each.value = each.def
		}
	}
	return site, nil
}

func (site Site) no_boards() error {
	return fmt.Errorf("no MiSTer boards: list them under boards: in %s or use --boards", site.file_name())
}

func (site Site) file_name() string {
	if site.Path == "" {
		return "$JOTEGO/regression.yaml"
	}
	return site.Path
}

// repository is the configured GitHub repository or, without one, the gh
// default repository of the working tree at source
func (site *Site) repository(ctx context.Context, source string) (string, error) {
	if site.Repository != "" {
		return site.Repository, nil
	}
	cmd := exec.CommandContext(ctx, "gh", "repo", "set-default", "--view")
	cmd.Dir = source
	out, e := cmd.Output()
	repo := strings.TrimSpace(string(out))
	if e != nil || repo == "" {
		return "", fmt.Errorf("no GitHub repository: set repository: in %s or run gh repo set-default", site.file_name())
	}
	site.Repository = repo
	return repo, nil
}
