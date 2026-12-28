/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-12-2026 */

package resets

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
)

type Crossing struct {
	File, Module, Clock, Reset, Port string
	Line                             int
}

type exception struct {
	core, module, clock, reset, reason string
}

var exceptions = []exception{
	{"cps1", "jtcps1_main", "clk48", "rst", "jtframe_68kdtack_cen gives no cen during reset"},
	{"cps15", "jtcps1_main", "clk48", "rst", "jtframe_68kdtack_cen gives no cen during reset"},
	{"cps2", "jtcps2_main", "clk48", "rst", "jtframe_68kdtack_cen gives no cen during reset"},
}

var (
	ignored_re    = regexp.MustCompile("(?s)\"(?:[^\"\\\\\n]|\\\\.)*\"|/\\*.*?\\*/|//[^\\n]*|`(?:ifdef|ifndef|elsif)\\s+\\w+|`(?:else|endif)\\b")
	instance_re   = regexp.MustCompile(`\b([A-Za-z_]\w*)\s*(?:#\s*\(|\s[A-Za-z_]\w*\s*(?:\[[^\]]*\]\s*)?\(\s*\.)`)
	named_re      = regexp.MustCompile(`^\s*[A-Za-z_]\w*\s*(?:\[[^\]]*\]\s*)?\(\s*\.`)
	connection_re = regexp.MustCompile(`\.(\w+)\s*\(\s*[~!]?\s*(\w+)\s*\)`)
	clock_re      = regexp.MustCompile(`^clk(24|48|96)?$`)
	reset_re      = regexp.MustCompile(`^rst(24|48|96)?$`)
	any_reset_re  = regexp.MustCompile(`\brst(24|48|96)?\b`)
)

func (c Crossing) String() string {
	return fmt.Sprintf("%s:%d: %s runs on %s but its port %s gets %s", c.File, c.Line, c.Module, c.Clock, c.Port, c.Reset)
}

func Check(core string) ([]Crossing, error) {
	e := macros.MakeMacros(core, "mister")
	if e != nil {
		return nil, e
	}
	found, e := scan_core(core, macros.IsSet("JTFRAME_SDRAM96"))
	if e != nil {
		return nil, e
	}
	return apply_exceptions(core, found)
}

func scan_core(core string, sdram96 bool) (found []Crossing, e error) {
	for _, pattern := range []string{"*.v", "*.sv"} {
		all_files, e := filepath.Glob(common.CorePath(core, "hdl", pattern))
		if e != nil {
			return nil, e
		}
		for _, path := range all_files {
			buf, e := os.ReadFile(path)
			if e != nil {
				return nil, e
			}
			for _, crossing := range scan(string(buf), sdram96) {
				crossing.File = filepath.Join("cores", core, "hdl", filepath.Base(path))
				found = append(found, crossing)
			}
		}
	}
	return found, nil
}

func scan(source string, sdram96 bool) (found []Crossing) {
	text := blank_ignored(source)
	all_resets := available_resets(source, text)
	for pos := 0; pos < len(text); {
		match := instance_re.FindStringSubmatchIndex(text[pos:])
		if match == nil {
			break
		}
		module := text[pos+match[2] : pos+match[3]]
		start := pos + match[2]
		ports, next := read_ports(text, pos+match[3])
		pos = next
		for _, crossing := range check_ports(ports, all_resets, sdram96) {
			crossing.Module = module
			crossing.Line = strings.Count(text[:start], "\n") + 1
			found = append(found, crossing)
		}
	}
	return found
}

func blank_ignored(source string) string {
	return ignored_re.ReplaceAllStringFunc(source, func(ignored string) string {
		return " " + strings.Repeat("\n", strings.Count(ignored, "\n"))
	})
}

func available_resets(source, text string) map[string]bool {
	all_resets := make(map[string]bool)
	if strings.Contains(source, "jtframe_game_ports.inc") || strings.Contains(source, "jtframe_common_ports.inc") {
		text = "rst rst24 rst48 rst96"
	}
	for _, name := range any_reset_re.FindAllString(text, -1) {
		all_resets[name] = true
	}
	return all_resets
}

func read_ports(text string, pos int) (string, int) {
	after := strings.TrimLeft(text[pos:], " \t\r\n")
	if strings.HasPrefix(after, "#") {
		_, pos = enclosed(text, pos)
		if !named_re.MatchString(text[pos:]) {
			return "", pos
		}
	}
	return enclosed(text, pos)
}

func enclosed(text string, pos int) (string, int) {
	open := strings.IndexByte(text[pos:], '(')
	if open < 0 {
		return "", len(text)
	}
	start, depth := pos+open+1, 1
	for k := start; k < len(text); k++ {
		switch text[k] {
		case '(':
			depth++
		case ')':
			depth--
		}
		if depth == 0 {
			return text[start:k], k + 1
		}
	}
	return "", start
}

func check_ports(ports string, all_resets map[string]bool, sdram96 bool) (found []Crossing) {
	clocks := make(map[string]string)
	all_connections := connection_re.FindAllStringSubmatch(ports, -1)
	for _, connection := range all_connections {
		if clock_re.MatchString(connection[2]) {
			clocks[connection[1]] = connection[2]
		}
	}
	for _, connection := range all_connections {
		port, reset := connection[1], connection[2]
		if !reset_re.MatchString(reset) {
			continue
		}
		candidates := clocks_for(port, clocks)
		if len(candidates) == 0 || !is_crossing(candidates, reset, all_resets, sdram96) {
			continue
		}
		found = append(found, Crossing{Clock: strings.Join(candidates, "/"), Reset: reset, Port: port})
	}
	return found
}

func clocks_for(port string, clocks map[string]string) (candidates []string) {
	name := strings.ReplaceAll(strings.ToLower(port), "reset", "rst")
	name = strings.TrimSuffix(strings.Replace(name, "rst", "clk", 1), "_n")
	if clock, found := clocks[name]; found {
		return []string{clock}
	}
	for _, clock := range clocks {
		if !slices.Contains(candidates, clock) {
			candidates = append(candidates, clock)
		}
	}
	slices.Sort(candidates)
	return candidates
}

func is_crossing(candidates []string, reset string, all_resets map[string]bool, sdram96 bool) bool {
	available := false
	for _, clock := range candidates {
		valid := resets_of(clock, sdram96)
		if slices.Contains(valid, reset) {
			return false
		}
		for _, name := range valid {
			available = available || all_resets[name]
		}
	}
	return available
}

func resets_of(clock string, sdram96 bool) []string {
	main_clock := "clk48"
	if sdram96 {
		main_clock = "clk96"
	}
	if clock == "clk" || clock == main_clock {
		return []string{"rst", "rst" + strings.TrimPrefix(main_clock, "clk")}
	}
	return []string{"rst" + strings.TrimPrefix(clock, "clk")}
}

func apply_exceptions(core string, found []Crossing) (bad []Crossing, e error) {
	used := make([]bool, len(exceptions))
	for _, crossing := range found {
		k := slices.IndexFunc(exceptions, func(x exception) bool { return x.matches(core, crossing) })
		if k < 0 {
			bad = append(bad, crossing)
		} else {
			used[k] = true
		}
	}
	for k, x := range exceptions {
		if x.core == core && !used[k] {
			e = common.JoinErrors(e, fmt.Errorf("remove the unused reset exception of %s in core %s", x.module, core))
		}
	}
	return bad, e
}

func (x exception) matches(core string, c Crossing) bool {
	return x.core == core && x.module == c.Module && x.clock == c.Clock && x.reset == c.Reset
}
