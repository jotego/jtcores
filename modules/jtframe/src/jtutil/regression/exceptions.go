/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	"jotego/jtframe/common"
)

const core_exceptions_name = "reg.yaml"

type core_exceptions struct {
	Exceptions []game_exception `yaml:"exceptions"`
}

type game_exception struct {
	Setname string `yaml:"setname" json:"-"`
	SndPeak uint32 `yaml:"snd_peak" json:"snd_peak"`
	Reason  string `yaml:"reason" json:"reason"`
}

func (r *runner) load_exceptions(core string) (map[string]*game_exception, error) {
	data, e := r.read_exceptions("cores/" + core + "/cfg/" + core_exceptions_name)
	if e != nil {
		return nil, e
	}
	games, e := parse_exceptions(data)
	if e != nil {
		return nil, fmt.Errorf("%s of %s: %w", core_exceptions_name, core, e)
	}
	return games, nil
}

func (r *runner) read_exceptions(path string) ([]byte, error) {
	if r.set_core != nil {
		data, e := os.ReadFile(filepath.Join(r.Source, path))
		if os.IsNotExist(e) {
			return nil, nil
		}
		return data, e
	}
	name, e := r.git("ls-tree", "--name-only", "--full-tree", r.commit, path)
	if e != nil || name == "" {
		return nil, e
	}
	data, e := exec.Command("git", "-C", r.Source, "show", r.commit+":"+path).Output()
	if e != nil {
		return nil, fmt.Errorf("git show %s:%s: %w", r.commit, path, e)
	}
	return data, nil
}

func parse_exceptions(data []byte) (map[string]*game_exception, error) {
	var file core_exceptions
	if e := common.UnmarshalYAML(data, &file); e != nil {
		return nil, e
	}
	games := map[string]*game_exception{}
	for _, x := range file.Exceptions {
		if x.Setname == "" || x.SndPeak == 0 || x.Reason == "" {
			return nil, fmt.Errorf("each exception needs setname, snd_peak and reason: %+v", x)
		}
		if strings.ContainsAny(x.Reason, "|\n") {
			return nil, fmt.Errorf("the reason for %s must be one line without |", x.Setname)
		}
		if games[x.Setname] != nil {
			return nil, fmt.Errorf("%s has two exceptions", x.Setname)
		}
		games[x.Setname] = &x
	}
	return games, nil
}

func (x *game_exception) allows(peaks *uint32) bool {
	return peaks == nil || *peaks == 0 || x != nil && *peaks <= x.SndPeak
}
