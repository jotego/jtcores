/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package vcd

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"sort"
	"strconv"
	"strings"
)

type FrameDiffOptions struct {
	InputFile string
	Scope     string
	When      string
	Ref       uint64
	Frames    string
	Keep      bool
	Verbose   bool
}

type frame_row struct {
	idx    int
	values []uint64
}

type frame_data struct {
	frame uint64
	rows  []frame_row
}

type frame_range struct {
	start uint64
	end   uint64
	open  bool
}

func RunFrameDiff(opt FrameDiffOptions) error {
	input_file, cleanup_input, err := resolve_frame_diff_input(opt)
	if err != nil {
		return err
	}
	defer cleanup_input()

	ln, signals, err := LoadVCD(input_file)
	if err != nil {
		return err
	}
	defer ln.Close()

	frame_signal := find_frame_count_signal(signals)
	if frame_signal == nil {
		return errors.New("frame_cnt signal not found in VCD")
	}

	scope_root, err := resolve_frame_diff_scope(signals, opt.Scope)
	if err != nil {
		return err
	}

	selected, err := select_frame_diff_signals(signals, scope_root, opt.Scope)
	if err != nil {
		return err
	}
	if len(selected) == 0 {
		return fmt.Errorf("no signals match %q", opt.Scope)
	}

	when, err := parse_frame_diff_when(signals, scope_root, opt.When)
	if err != nil {
		return err
	}

	frames, err := collect_frame_diff_data(ln, signals, frame_signal, selected, when)
	if err != nil {
		return err
	}

	ref_frame, ok := frames[opt.Ref]
	if !ok {
		return fmt.Errorf("reference frame %d is incomplete or not present", opt.Ref)
	}

	ranges, err := parse_frame_diff_ranges(opt.Frames, opt.Ref)
	if err != nil {
		return err
	}
	target_frames := select_frame_diff_frames(frames, ranges, opt.Ref)
	if len(target_frames) == 0 {
		return errors.New("no complete comparison frames found")
	}

	col_names := frame_diff_column_names(selected, scope_root)
	ref_path := "ref-frame.vcd"
	compare_path := ""
	if err := write_frame_diff_csv(ref_path, col_names, selected, ref_frame); err != nil {
		return err
	}
	if !opt.Keep {
		defer os.Remove(ref_path)
	}

	var last_compare string
	for _, frame := range target_frames {
		if frame == opt.Ref {
			continue
		}
		data, ok := frames[frame]
		if !ok {
			continue
		}
		if compare_path != "" {
			_ = os.Remove(compare_path)
		}
		compare_path = fmt.Sprintf("frame-%d.vcd", frame)
		if err := write_frame_diff_csv(compare_path, col_names, selected, data); err != nil {
			return err
		}
		last_compare = compare_path

		out, diff_found, err := run_sdiff(ref_path, compare_path)
		if err != nil {
			return err
		}
		if len(out) != 0 {
			fmt.Print(limit_frame_diff_output(out, opt.Verbose))
		}
		if diff_found {
			print_frame_diff_mismatch(opt.Ref, frame, col_names, selected, ref_frame, data)
			break
		}
	}

	if opt.Keep {
		if last_compare != "" {
			fmt.Printf("Keeping %s and %s\n", ref_path, last_compare)
		} else {
			fmt.Printf("Keeping %s\n", ref_path)
		}
	} else if compare_path != "" {
		defer os.Remove(compare_path)
	}

	return nil
}

type frame_diff_when struct {
	signal   *VCDSignal
	expected uint64
}

func parse_frame_diff_when(ss VCDData, scope_root string, expr string) (*frame_diff_when, error) {
	expr = strings.TrimSpace(expr)
	if expr == "" {
		return nil, nil
	}
	tokens := strings.Split(expr, "==")
	if len(tokens) != 2 {
		return nil, fmt.Errorf("invalid --when %q: only name==0 or name==1 is supported", expr)
	}
	name := strings.TrimSpace(tokens[0])
	value := strings.TrimSpace(tokens[1])
	if name == "" || value == "" {
		return nil, fmt.Errorf("invalid --when %q: only name==0 or name==1 is supported", expr)
	}
	if value != "0" && value != "1" {
		return nil, fmt.Errorf("invalid --when %q: only name==0 or name==1 is supported", expr)
	}
	sig := resolve_frame_diff_when_signal(ss, scope_root, name)
	if sig == nil {
		return nil, fmt.Errorf("signal %q in --when not found in VCD", name)
	}
	return &frame_diff_when{
		signal:   sig,
		expected: uint64(value[0] - '0'),
	}, nil
}

func resolve_frame_diff_when_signal(ss VCDData, scope_root string, name string) *VCDSignal {
	if strings.Contains(name, ".") {
		return ss.Get(name)
	}
	if scope_root != "" {
		return ss.Get(scope_root + "." + name)
	}
	return ss.Get(name)
}

func resolve_frame_diff_input(opt FrameDiffOptions) (string, func(), error) {
	input := opt.InputFile
	if input == "" {
		input = "test.fst"
	}
	ext := strings.ToLower(filepath.Ext(input))
	switch ext {
	case ".vcd":
		return input, func() {}, nil
	case ".fst":
		output := strings.TrimSuffix(input, ext) + ".vcd"
		input_info, err := os.Stat(input)
		if err != nil {
			return "", nil, err
		}
		if output_info, err := os.Stat(output); err == nil && !input_info.ModTime().After(output_info.ModTime()) {
			return output, func() {}, nil
		}
		if opt.Verbose {
			fmt.Printf("Starting vcd2fst conversion: %s -> %s\n", input, output)
		}
		cmd := exec.Command("fst2vcd", "-o", output, input)
		cmd.Stdout = os.Stdout
		cmd.Stderr = os.Stderr
		if err := cmd.Run(); err != nil {
			return "", nil, err
		}
		return output, func() {}, nil
	default:
		return "", nil, fmt.Errorf("unsupported input type %q", input)
	}
}

func find_frame_count_signal(ss VCDData) *VCDSignal {
	all := ss.GetAll("frame_cnt", false)
	if len(all) == 0 {
		return nil
	}
	if len(all) == 1 {
		return all[0]
	}
	for _, each := range all {
		if strings.Contains(each.Scope, "game_test") {
			return each
		}
	}
	sort.Slice(all, func(i, j int) bool {
		return strings.Compare(all[i].FullName(), all[j].FullName()) < 0
	})
	return all[0]
}

func resolve_frame_diff_scope(ss VCDData, scope string) (string, error) {
	scope_pattern, _, err := split_frame_diff_pattern(scope)
	if err != nil {
		return "", err
	}
	if scope_pattern == "" {
		return "", errors.New("scope pattern is required")
	}
	candidates := frame_diff_scope_candidates(ss, scope_pattern)
	if len(candidates) == 0 {
		return "", fmt.Errorf("cannot find any instance matching %q", scope_pattern)
	}
	if len(candidates) > 1 {
		fmt.Printf("More than one instance matches %q:\n", scope_pattern)
		for _, each := range candidates {
			fmt.Printf("  %s\n", each)
		}
		return "", fmt.Errorf("scope pattern %q is ambiguous", scope_pattern)
	}
	return candidates[0], nil
}

func frame_diff_scope_candidates(ss VCDData, scope string) []string {
	pattern := split_frame_diff_scope_pattern(scope)
	if len(pattern) == 0 {
		return nil
	}
	candidates := make(map[string]bool)
	for _, sig := range ss {
		segments := strings.Split(sig.Scope, ".")
		for idx := range segments {
			if idx+len(pattern) > len(segments) {
				break
			}
			matched := true
			for off, token := range pattern {
				if segments[idx+off] != token {
					matched = false
					break
				}
			}
			if matched {
				candidate := strings.Join(segments[:idx+len(pattern)], ".")
				candidates[candidate] = true
			}
		}
	}
	out := make([]string, 0, len(candidates))
	for candidate := range candidates {
		out = append(out, candidate)
	}
	sort.Slice(out, func(i, j int) bool {
		return strings.Compare(out[i], out[j]) < 0
	})
	return out
}

func split_frame_diff_scope_pattern(scope string) []string {
	parts := strings.FieldsFunc(scope, func(r rune) bool {
		return r == '/' || r == '.'
	})
	filtered := parts[:0]
	for _, part := range parts {
		if part != "" {
			filtered = append(filtered, part)
		}
	}
	return filtered
}

func select_frame_diff_signals(ss VCDData, scope_root string, scope_arg string) ([]*VCDSignal, error) {
	_, signal_pattern, err := split_frame_diff_pattern(scope_arg)
	if err != nil {
		return nil, err
	}
	patterns := expand_frame_diff_braces(signal_pattern)
	matches := make([]*VCDSignal, 0, len(ss))
	for _, sig := range ss {
		if sig.Name == "frame_cnt" {
			continue
		}
		if scope_root != "" {
			if sig.Scope != scope_root && !strings.HasPrefix(sig.Scope, scope_root+".") {
				continue
			}
		}
		for _, pat := range patterns {
			ok, err := filepath.Match(pat, sig.Name)
			if err != nil {
				return nil, err
			}
			if ok {
				matches = append(matches, sig)
				break
			}
		}
	}
	sort.Slice(matches, func(i, j int) bool {
		return strings.Compare(matches[i].FullName(), matches[j].FullName()) < 0
	})
	return matches, nil
}

func split_frame_diff_pattern(pattern string) (string, string, error) {
	first := strings.Index(pattern, "/")
	if first == -1 {
		return pattern, "*", nil
	}
	if strings.LastIndex(pattern, "/") != first {
		return "", "", fmt.Errorf("scope %q may contain at most one / separator", pattern)
	}
	return pattern[:first], pattern[first+1:], nil
}

func expand_frame_diff_braces(pattern string) []string {
	if pattern == "" {
		return []string{pattern}
	}
	start := -1
	depth := 0
	for i, r := range pattern {
		switch r {
		case '{':
			if depth == 0 && start == -1 {
				start = i
			}
			depth++
		case '}':
			if depth == 0 {
				return []string{pattern}
			}
			depth--
			if depth == 0 && start != -1 {
				prefix := pattern[:start]
				body := pattern[start+1 : i]
				suffix := pattern[i+1:]
				parts := split_frame_diff_brace_items(body)
				out := make([]string, 0, len(parts))
				for _, part := range parts {
					out = append(out, expand_frame_diff_braces(prefix+part+suffix)...)
				}
				return out
			}
		}
	}
	return []string{pattern}
}

func split_frame_diff_brace_items(body string) []string {
	if body == "" {
		return []string{""}
	}
	depth := 0
	start := 0
	items := make([]string, 0, 2)
	for i, r := range body {
		switch r {
		case '{':
			depth++
		case '}':
			if depth > 0 {
				depth--
			}
		case ',':
			if depth == 0 {
				items = append(items, body[start:i])
				start = i + 1
			}
		}
	}
	items = append(items, body[start:])
	return items
}

func collect_frame_diff_data(file *LnFile, ss VCDData, frame_sig *VCDSignal, selected []*VCDSignal, when *frame_diff_when) (map[uint64]*frame_data, error) {
	frame_rows := make(map[uint64]*frame_data)
	current_frame := frame_sig.Value
	current := &frame_data{frame: current_frame}
	last_values := frame_diff_snapshot(selected)
	if frame_diff_when_matches(when) {
		current.rows = append(current.rows, frame_row{
			idx:    0,
			values: last_values,
		})
	}

	for file.NextVCD(ss) {
		values := frame_diff_snapshot(selected)
		next_frame := frame_sig.Value
		if next_frame != current_frame {
			if len(current.rows) > 0 {
				frame_rows[current_frame] = current
			}
			current_frame = next_frame
			current = &frame_data{frame: current_frame}
			last_values = values
			if frame_diff_when_matches(when) {
				current.rows = append(current.rows, frame_row{
					idx:    0,
					values: values,
				})
			}
			continue
		}
		if !frame_diff_values_equal(last_values, values) {
			if frame_diff_when_matches(when) {
				current.rows = append(current.rows, frame_row{
					idx:    len(current.rows),
					values: values,
				})
			}
			last_values = values
		}
	}
	if e := file.Err(); e != nil {
		return nil, e
	}
	if len(current.rows) > 0 {
		frame_rows[current_frame] = current
	}
	return frame_rows, nil
}

func frame_diff_when_matches(when *frame_diff_when) bool {
	if when == nil {
		return true
	}
	return when.signal.Value == when.expected
}

func frame_diff_snapshot(selected []*VCDSignal) []uint64 {
	values := make([]uint64, len(selected))
	for i, sig := range selected {
		values[i] = sig.FullValue()
	}
	return values
}

func frame_diff_values_equal(a, b []uint64) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}

func parse_frame_diff_ranges(spec string, ref uint64) ([]frame_range, error) {
	if strings.TrimSpace(spec) == "" {
		next := ref + 1
		return []frame_range{{start: next, end: next}}, nil
	}
	parts := strings.Split(spec, ",")
	ranges := make([]frame_range, 0, len(parts))
	for _, part := range parts {
		part = strings.TrimSpace(part)
		if part == "" {
			continue
		}
		if !strings.Contains(part, "-") {
			value, err := strconv.ParseUint(part, 10, 64)
			if err != nil {
				return nil, err
			}
			ranges = append(ranges, frame_range{start: value, end: value})
			continue
		}
		tokens := strings.SplitN(part, "-", 2)
		start, err := strconv.ParseUint(strings.TrimSpace(tokens[0]), 10, 64)
		if err != nil {
			return nil, err
		}
		r := frame_range{start: start}
		if strings.TrimSpace(tokens[1]) == "" {
			r.open = true
		} else {
			end, err := strconv.ParseUint(strings.TrimSpace(tokens[1]), 10, 64)
			if err != nil {
				return nil, err
			}
			if end < start {
				return nil, fmt.Errorf("invalid frame range %q", part)
			}
			r.end = end
		}
		ranges = append(ranges, r)
	}
	if len(ranges) == 0 {
		next := ref + 1
		return []frame_range{{start: next, end: next}}, nil
	}
	return ranges, nil
}

func select_frame_diff_frames(frames map[uint64]*frame_data, ranges []frame_range, ref uint64) []uint64 {
	available := make([]uint64, 0, len(frames))
	for frame := range frames {
		available = append(available, frame)
	}
	slices.Sort(available)

	if len(ranges) == 0 {
		next := ref + 1
		ranges = []frame_range{{start: next, end: next}}
	}

	selected := make(map[uint64]bool)
	for _, rg := range ranges {
		for _, frame := range available {
			if frame < rg.start {
				continue
			}
			if !rg.open && frame > rg.end {
				continue
			}
			selected[frame] = true
		}
	}
	out := make([]uint64, 0, len(selected))
	for frame := range selected {
		if frame != ref {
			out = append(out, frame)
		}
	}
	slices.Sort(out)
	return out
}

func frame_diff_column_names(selected []*VCDSignal, scope_root string) []string {
	raw := make([]string, len(selected))
	counts := make(map[string]int)
	for i, sig := range selected {
		raw[i] = frame_diff_display_name(sig, scope_root)
		counts[raw[i]]++
	}
	names := make([]string, len(selected))
	for i, sig := range selected {
		name := raw[i]
		if counts[name] == 1 {
			names[i] = name
			continue
		}
		rel := strings.TrimPrefix(sig.Scope, scope_root)
		rel = strings.TrimPrefix(rel, ".")
		if rel != "" {
			names[i] = strings.ReplaceAll(rel, ".", "/") + "/" + sig.Name
			continue
		}
		names[i] = fmt.Sprintf("%s_%d", name, i)
	}
	return names
}

func frame_diff_display_name(sig *VCDSignal, scope_root string) string {
	name := sig.Name
	if scope_root == "" {
		return name
	}
	if sig.Scope == scope_root {
		return name
	}
	rel := strings.TrimPrefix(sig.Scope, scope_root+".")
	if rel == "" {
		return name
	}
	return strings.ReplaceAll(rel, ".", "/") + "/" + sig.Name
}

func write_frame_diff_csv(path string, headers []string, selected []*VCDSignal, data *frame_data) error {
	f, err := os.Create(path)
	if err != nil {
		return err
	}
	defer f.Close()

	if _, err := fmt.Fprint(f, "#"); err != nil {
		return err
	}
	for _, header := range headers {
		if _, err := fmt.Fprintf(f, ",%s", header); err != nil {
			return err
		}
	}
	if _, err := fmt.Fprintln(f); err != nil {
		return err
	}
	for _, row := range data.rows {
		if _, err := fmt.Fprintf(f, "%d", row.idx); err != nil {
			return err
		}
		for i, value := range row.values {
			width := frame_diff_signal_digits(selected[i])
			if _, err := fmt.Fprintf(f, ",%0*X", width, value); err != nil {
				return err
			}
		}
		if _, err := fmt.Fprintln(f); err != nil {
			return err
		}
	}
	return nil
}

func frame_diff_signal_digits(sig *VCDSignal) int {
	bits := sig.MSB - sig.LSB + 1
	if bits <= 0 {
		return 1
	}
	digits := max((bits+3)/4, 1)
	return digits
}

func run_sdiff(ref_path, compare_path string) (string, bool, error) {
	cmd := exec.Command("sdiff", "-s", ref_path, compare_path)
	out, err := cmd.CombinedOutput()
	if err == nil {
		return string(out), false, nil
	}
	if exit_err, ok := errors.AsType[*exec.ExitError](err); ok {
		if exit_err.ExitCode() == 1 {
			return string(out), true, nil
		}
	}
	return string(out), false, err
}

func limit_frame_diff_output(out string, verbose bool) string {
	if verbose {
		return out
	}
	lines := strings.Split(strings.TrimRight(out, "\n"), "\n")
	if len(lines) <= 10 {
		return out
	}
	var sb strings.Builder
	for i := range 10 {
		sb.WriteString(lines[i])
		sb.WriteByte('\n')
	}
	sb.WriteString("...\n")
	return sb.String()
}

func print_frame_diff_mismatch(ref_frame, compare_frame uint64, headers []string, selected []*VCDSignal, ref, compare *frame_data) {
	idx, ref_row, cmp_row, ok := find_first_frame_diff_row(ref, compare)
	if !ok {
		return
	}
	fmt.Printf("Frame   #")
	for _, header := range headers {
		fmt.Printf("    %s", header)
	}
	fmt.Println()
	print_frame_diff_row(ref_frame, idx, headers, selected, ref_row)
	print_frame_diff_row(compare_frame, idx, headers, selected, cmp_row)
}

func find_first_frame_diff_row(ref, compare *frame_data) (int, []uint64, []uint64, bool) {
	limit := min(len(compare.rows), len(ref.rows))
	for i := range limit {
		if !frame_diff_values_equal(ref.rows[i].values, compare.rows[i].values) {
			return i, ref.rows[i].values, compare.rows[i].values, true
		}
	}
	if len(ref.rows) != len(compare.rows) {
		if len(ref.rows) > len(compare.rows) {
			return len(compare.rows), ref.rows[len(compare.rows)].values, nil, true
		}
		return len(ref.rows), nil, compare.rows[len(ref.rows)].values, true
	}
	return 0, nil, nil, false
}

func print_frame_diff_row(frame uint64, idx int, headers []string, selected []*VCDSignal, values []uint64) {
	fmt.Printf("%-7d %-4d", frame, idx)
	for i, header := range headers {
		if values == nil || i >= len(values) {
			fmt.Printf(" %-*s", len(header), "-")
			continue
		}
		raw := fmt.Sprintf("%0*X", frame_diff_signal_digits(selected[i]), values[i])
		fmt.Printf(" %-*s", max_int(len(header), len(raw)), raw)
	}
	fmt.Println()
}

func max_int(a, b int) int {
	if a > b {
		return a
	}
	return b
}
