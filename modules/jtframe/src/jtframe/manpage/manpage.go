/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 6-12-2026 */

// Package manpage checks the hand-maintained man pages in doc/man against
// the cobra commands of jtframe and jtutil. The pages are the full
// documentation; the command help only gives a summary and points to them.
//
// Each visible top-level command has its page, doc/man/<tool>/<tool>-<command>.1,
// and the root command has doc/man/<tool>.1. A nested command may have its
// own page, named after its whole path, or be documented in the page of its
// parent. Every page has a doc/man/man1 entry, gives its name in the NAME
// section, documents every flag of the commands it covers and is the one
// that the command help points to.
package manpage

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/spf13/cobra"
	"github.com/spf13/pflag"
)

// Check returns the problems found in the pages under mandir for root and
// its subcommands
func Check(root *cobra.Command, mandir string) error {
	chk := checker{mandir: mandir, tool: root.Name(), texts: map[string]string{}}
	chk.command(root, "")
	chk.root_lists_commands(root)
	chk.no_stale_pages()
	return errors.Join(chk.errs...)
}

type checker struct {
	mandir, tool string
	texts        map[string]string // page name -> normalized text
	errs         []error
}

func (chk *checker) fail(format string, args ...any) {
	chk.errs = append(chk.errs, fmt.Errorf(format, args...))
}

func visible(cmd *cobra.Command) bool {
	return !cmd.Hidden && cmd.Name() != "help" && cmd.Name() != "completion"
}

func page_name(cmd *cobra.Command) string {
	return strings.ReplaceAll(cmd.CommandPath(), " ", "-")
}

func (chk *checker) page_path(page string) string {
	if page == chk.tool {
		return filepath.Join(chk.mandir, page+".1")
	}
	return filepath.Join(chk.mandir, chk.tool, page+".1")
}

// command checks cmd, whose parent is documented in parent_page
func (chk *checker) command(cmd *cobra.Command, parent_page string) {
	if !visible(cmd) {
		return
	}
	page := page_name(cmd)
	own := chk.load(page)
	top_level := !cmd.HasParent() || !cmd.Parent().HasParent()
	switch {
	case own:
		chk.points_to(cmd, page, true)
	case top_level:
		chk.fail("%s: missing man page %s", cmd.CommandPath(), chk.page_path(page))
		return
	default:
		page = parent_page
		chk.points_to(cmd, page, false)
	}
	chk.documents_flags(cmd, page)
	for _, sub := range cmd.Commands() {
		chk.command(sub, page)
	}
}

// load reads and checks a page the first time it is used
func (chk *checker) load(page string) bool {
	if _, done := chk.texts[page]; done {
		return true
	}
	path := chk.page_path(page)
	raw, e := os.ReadFile(path)
	if e != nil {
		return false
	}
	text := normalize(string(raw))
	chk.texts[page] = text
	if !regexp.MustCompile(`(?m)^\.SH NAME\n` + regexp.QuoteMeta(page) + ` - `).MatchString(text) {
		chk.fail("%s: the NAME section must start with \"%s \\- \"", path, page)
	}
	if strings.Contains(text, "help2man") {
		chk.fail("%s: the page is maintained by hand, not by help2man", path)
	}
	link := filepath.Join(chk.mandir, "man1", page+".1")
	want := ".so " + strings.TrimPrefix(path, chk.mandir+string(filepath.Separator))
	want = strings.Replace(want, ".so ", ".so ../", 1)
	if got, e := os.ReadFile(link); e != nil || strings.TrimSpace(string(got)) != want {
		chk.fail("%s: missing or wrong, it must hold \"%s\"", link, want)
	}
	return true
}

var man_ref = regexp.MustCompile(`"man ([^"]+)"`)

// points_to checks that the help of cmd refers to page
func (chk *checker) points_to(cmd *cobra.Command, page string, required bool) {
	ref := man_ref.FindStringSubmatch(cmd.Long)
	switch {
	case ref == nil && required:
		chk.fail("%s: its Long help must end with man_blurb(%q, ...)", cmd.CommandPath(), page)
	case ref != nil && ref[1] != page && cmd.HasParent():
		chk.fail("%s: its help points to \"man %s\", but it is documented in %s", cmd.CommandPath(), ref[1], page)
	}
}

func (chk *checker) documents_flags(cmd *cobra.Command, page string) {
	text := chk.texts[page]
	check := func(flag *pflag.Flag) {
		if flag.Hidden || flag.Name == "help" {
			return
		}
		if !regexp.MustCompile(`--` + regexp.QuoteMeta(flag.Name) + `([^-\w]|$)`).MatchString(text) {
			chk.fail("%s: flag --%s is not in %s", cmd.CommandPath(), flag.Name, chk.page_path(page))
		}
	}
	cmd.LocalNonPersistentFlags().VisitAll(check)
	cmd.PersistentFlags().VisitAll(check)
}

// the root page lists each top-level command as an item
func (chk *checker) root_lists_commands(root *cobra.Command) {
	text := chk.texts[root.Name()]
	for _, cmd := range root.Commands() {
		if !visible(cmd) {
			continue
		}
		if !strings.Contains(text, "\n.B "+cmd.Name()+"\n") {
			chk.fail("%s: command %s is not listed as \".B %s\"", chk.page_path(root.Name()), cmd.Name(), cmd.Name())
		}
	}
}

// every page of the tool belongs to a command
func (chk *checker) no_stale_pages() {
	all, _ := filepath.Glob(filepath.Join(chk.mandir, chk.tool, "*.1"))
	for _, path := range all {
		page := strings.TrimSuffix(filepath.Base(path), ".1")
		if _, used := chk.texts[page]; !used {
			chk.fail("%s: no %s command uses this page", path, chk.tool)
		}
	}
}

var font_escape = regexp.MustCompile(`\\f[BIRP]|\\f\(..|\\[,/&]`)

// normalize removes the roff escapes that hide flag names
func normalize(text string) string {
	text = font_escape.ReplaceAllString(text, "")
	return strings.ReplaceAll(text, `\-`, "-")
}
