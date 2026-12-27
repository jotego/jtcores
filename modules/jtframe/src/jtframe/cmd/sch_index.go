package cmd

import (
	"fmt"
	"io"
	"io/fs"
	"net/url"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"text/scanner"
)

type schematic_link struct {
	title, path string
}

func (job *schematic_export) write_index() error {
	projects := make(map[string]schematic_project)
	for _, project := range job.projects {
		projects[project.pdf_name()] = project
	}
	var links []schematic_link
	err := fs.WalkDir(os.DirFS(job.output), ".", func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.EqualFold(filepath.Ext(path), ".pdf") {
			return nil
		}
		if !entry.Type().IsRegular() {
			return fmt.Errorf("expected a regular PDF file at %s", path)
		}
		if err := check_pdf(filepath.Join(job.output, path)); err != nil {
			return err
		}
		title := ""
		if project, ok := projects[path]; ok {
			title, err = project.index_title()
			if err != nil {
				return err
			}
		}
		if title == "" {
			title = strings.ReplaceAll(strings.TrimSuffix(filepath.Base(path), filepath.Ext(path)), "_", " ")
		}
		links = append(links, schematic_link{title, path})
		return nil
	})
	if err != nil {
		return err
	}
	if len(links) == 0 {
		return fmt.Errorf("no schematic PDFs in %s", job.output)
	}
	sort.Slice(links, func(i, j int) bool {
		a, b := strings.ToLower(links[i].title), strings.ToLower(links[j].title)
		if a == b {
			return links[i].path < links[j].path
		}
		return a < b
	})
	return os.WriteFile(filepath.Join(job.output, "README.md"), render_index(links), 0644)
}

func check_pdf(path string) error {
	f, err := os.Open(path)
	if err != nil {
		return err
	}
	defer f.Close()
	var header [5]byte
	if _, err = io.ReadFull(f, header[:]); err != nil || string(header[:]) != "%PDF-" {
		return fmt.Errorf("missing PDF header in %s", path)
	}
	return nil
}

func (p schematic_project) index_title() (string, error) {
	if title := strings.Join(strings.Fields(p.Title), " "); title != "" {
		return title, nil
	}
	file, err := os.Open(p.source())
	if err != nil {
		return "", err
	}
	defer file.Close()
	return kicad_title(file), nil
}

func kicad_title(r io.Reader) string {
	var s scanner.Scanner
	s.Init(r)
	s.Mode = scanner.ScanIdents | scanner.ScanStrings
	depth := 0
	in_block := false
	for tok := s.Scan(); tok != scanner.EOF; tok = s.Scan() {
		switch tok {
		case '(':
			depth++
			s.Scan()
			key := s.TokenText()
			if depth == 2 {
				if key == "lib_symbols" {
					return ""
				}
				in_block = key == "title_block"
			}
			if depth == 3 && in_block && key == "title" && s.Scan() == scanner.String {
				title, err := strconv.Unquote(s.TokenText())
				if err == nil {
					return strings.Join(strings.Fields(title), " ")
				}
				return ""
			}
		case ')':
			depth--
		}
	}
	return ""
}

func render_index(links []schematic_link) []byte {
	var text strings.Builder
	text.WriteString("# KiCad Schematics\n\n")
	text.WriteString("These schematics were drawn from original PCBs for maintenance. The KiCad files are in [JTCORES](https://github.com/jotego/jtcores). Some of these schematics have been authored by the JT team and others by Skutis.\n\n")
	text.WriteString("| Game or board | Schematic |\n|:---|:---|\n")
	escape := strings.NewReplacer("\\", "\\\\", "|", "\\|", "[", "\\[", "]", "\\]", "*", "\\*", "_", "\\_", "<", "\\<", ">", "\\>", "\x60", "\\\x60")
	for _, link := range links {
		href := (&url.URL{Path: link.path}).EscapedPath()
		fmt.Fprintf(&text, "| %s | [%s](%s) |\n", escape.Replace(link.title), escape.Replace(link.path), href)
	}
	return []byte(text.String())
}
