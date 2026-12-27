/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import (
	"path/filepath"
	"testing"

	"jotego/jtframe/manpage"
)

// Every visible command has a man page that documents all its flags. See
// package manpage for the rules
func TestManPages(t *testing.T) {
	if e := manpage.Check(rootCmd, filepath.Join("..", "..", "..", "doc", "man")); e != nil {
		t.Error(e)
	}
}
