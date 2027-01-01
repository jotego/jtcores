/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package common

import (
	"errors"
	"fmt"
	"io/fs"
	"os"

	"gopkg.in/yaml.v2"
)

func GameModule(corename string) (string, error) {
	path := ConfigFilePath(corename, "mem.yaml")
	buf, e := os.ReadFile(path)
	if errors.Is(e, fs.ErrNotExist) {
		return corename, nil
	}
	if e != nil {
		return "", e
	}
	var cfg struct {
		Game string `yaml:"game"`
	}
	if e := yaml.Unmarshal(buf, &cfg); e != nil {
		return "", fmt.Errorf("%s: %w", path, e)
	}
	if cfg.Game == "" {
		return corename, nil
	}
	return cfg.Game, nil
}
