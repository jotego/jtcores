/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package lineedit

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"os"
	"strings"
	"unicode"

	"golang.org/x/term"
)

// Terminal reads interactive lines with readline-style editing support.
type Terminal struct {
	in           *os.File
	out          *os.File
	prompt       string
	history      []string
	history_pos  int
	pending_line string
	kill_buffer  string
}

// NewTerminal creates a terminal prompt reader using the provided input/output.
func NewTerminal(in, out *os.File, prompt string) *Terminal {
	return &Terminal{
		in:          in,
		out:         out,
		prompt:      prompt,
		history_pos: 0,
	}
}

// ReadLine reads one editable command line from terminal input.
func (t *Terminal) ReadLine() (string, bool, error) {
	reader := bufio.NewReader(t.in)
	fmt.Fprint(t.out, t.prompt)
	old_state, err := term.MakeRaw(int(t.in.Fd()))
	if err != nil {
		return "", false, err
	}
	defer term.Restore(int(t.in.Fd()), old_state)
	t.history_pos = len(t.history)
	t.pending_line = ""
	buffer := []rune{}
	cursor := 0

	for {
		ch, _, err := reader.ReadRune()
		if err != nil {
			fmt.Fprint(t.out, "\r\n")
			if errors.Is(err, io.EOF) {
				return "", false, nil
			}
			return "", false, err
		}
		done := t.process_key(reader, ch, &buffer, &cursor)
		if done == read_continue {
			continue
		}
		if done == read_line_ok {
			line := string(buffer)
			t.history_pos = len(t.history)
			t.pending_line = ""
			return line, true, nil
		}
		return "", false, nil
	}
}

type read_state int

const (
	read_continue read_state = iota
	read_line_ok
	read_line_eof_or_cancel
)

func (t *Terminal) process_key(reader *bufio.Reader, ch rune, buffer *[]rune, cursor *int) read_state {
	switch ch {
	case '\r', '\n':
		return t.handle_line_break(*buffer)
	case '\x03': // Ctrl+C
		return t.handle_ctrl_c()
	case '\x04': // Ctrl+D
		return t.handle_ctrl_d(*buffer)
	case '\x7f', '\b':
		return t.handle_backspace(buffer, cursor)
	case '\x1b':
		t.handle_escape(reader, buffer, cursor)
		return read_continue
	case '\x15': // Ctrl+U
		return t.handle_ctrl_u(buffer, cursor)
	case '\x17': // Ctrl+W
		return t.handle_ctrl_w(buffer, cursor)
	case '\x0c': // Ctrl+L
		return t.handle_ctrl_l(buffer, cursor)
	case '\x01': // Ctrl+A
		return t.handle_ctrl_a(buffer, cursor)
	case '\x05': // Ctrl+E
		return t.handle_ctrl_e(buffer, cursor)
	case '\x0b': // Ctrl+K
		return t.handle_ctrl_k(buffer, cursor)
	case '\x19': // Ctrl+Y
		return t.handle_ctrl_y(buffer, cursor)
	default:
		if ch < 0x20 {
			return read_continue
		}
		return t.handle_input(ch, buffer, cursor)
	}
}

func (t *Terminal) handle_line_break(buffer []rune) read_state {
	fmt.Fprint(t.out, "\r\n")
	t.history_push(string(buffer))
	return read_line_ok
}

func (t *Terminal) handle_ctrl_c() read_state {
	fmt.Fprint(t.out, "\r\n")
	return read_line_eof_or_cancel
}

func (t *Terminal) handle_ctrl_d(buffer []rune) read_state {
	if len(buffer) == 0 {
		fmt.Fprint(t.out, "\r\n")
		return read_line_eof_or_cancel
	}
	return read_continue
}

func (t *Terminal) handle_backspace(buffer *[]rune, cursor *int) read_state {
	if *cursor > 0 {
		*cursor--
		*buffer = append((*buffer)[:*cursor], (*buffer)[*cursor+1:]...)
		t.redraw(*buffer, *cursor)
	}
	return read_continue
}

func (t *Terminal) handle_ctrl_u(buffer *[]rune, cursor *int) read_state {
	*buffer = []rune{}
	*cursor = 0
	t.redraw(*buffer, *cursor)
	return read_continue
}

func (t *Terminal) handle_ctrl_w(buffer *[]rune, cursor *int) read_state {
	if *cursor > 0 {
		var new_cursor int
		*buffer, new_cursor = t.delete_word_before_cursor(*buffer, *cursor)
		*cursor = new_cursor
		t.redraw(*buffer, *cursor)
	}
	return read_continue
}

func (t *Terminal) handle_ctrl_a(buffer *[]rune, cursor *int) read_state {
	*cursor = 0
	t.redraw(*buffer, *cursor)
	return read_continue
}

func (t *Terminal) handle_ctrl_e(buffer *[]rune, cursor *int) read_state {
	*cursor = len(*buffer)
	t.redraw(*buffer, *cursor)
	return read_continue
}

func (t *Terminal) handle_ctrl_k(buffer *[]rune, cursor *int) read_state {
	if *cursor < len(*buffer) {
		t.kill_buffer = string((*buffer)[*cursor:])
		*buffer = (*buffer)[:*cursor]
	} else {
		t.kill_buffer = ""
	}
	t.redraw(*buffer, *cursor)
	return read_continue
}

func (t *Terminal) handle_ctrl_y(buffer *[]rune, cursor *int) read_state {
	if t.kill_buffer == "" {
		return read_continue
	}
	kill := []rune(t.kill_buffer)
	*buffer = append((*buffer)[:*cursor], append(kill, (*buffer)[*cursor:]...)...)
	*cursor += len(kill)
	t.redraw(*buffer, *cursor)
	return read_continue
}

func (t *Terminal) handle_ctrl_l(buffer *[]rune, cursor *int) read_state {
	t.clear_screen()
	t.redraw(*buffer, *cursor)
	return read_continue
}

func (t *Terminal) handle_input(ch rune, buffer *[]rune, cursor *int) read_state {
	*buffer = append(*buffer, 0)
	copy((*buffer)[*cursor+1:], (*buffer)[*cursor:])
	(*buffer)[*cursor] = ch
	*cursor++
	t.redraw(*buffer, *cursor)
	return read_continue
}

// Close restores terminal state and frees reader resources.
// Close releases prompt reader resources.
func (t *Terminal) Close() error {
	return nil
}

func (t *Terminal) handle_escape(reader *bufio.Reader, buffer *[]rune, cursor *int) {
	ch, _, err := reader.ReadRune()
	if err != nil {
		return
	}
	if ch != '[' {
		t.handle_legacy_escape(ch, buffer, cursor)
		return
	}
	seq, ok := ReadCSI(reader)
	if !ok {
		return
	}
	t.handle_csi_escape(seq, buffer, cursor)
}

// ReadCSI reads the rest of a CSI escape sequence, after ESC [, up to its
// final letter or ~
func ReadCSI(reader *bufio.Reader) (string, bool) {
	seq := make([]rune, 0, 8)
	for {
		ch, _, err := reader.ReadRune()
		if err != nil {
			return "", false
		}
		seq = append(seq, ch)
		if ch >= 'A' && ch <= 'Z' || ch >= 'a' && ch <= 'z' || ch == '~' {
			return string(seq), true
		}
		if len(seq) > 12 {
			return "", false
		}
	}
}

func (t *Terminal) handle_legacy_escape(ch rune, buffer *[]rune, cursor *int) bool {
	switch ch {
	case 'b':
		*cursor = t.move_word_left(*buffer, *cursor)
	case 'f':
		*cursor = t.move_word_right(*buffer, *cursor)
	case 'd':
		*buffer = t.delete_word_after_cursor(*buffer, *cursor)
	case '\x7f':
		*buffer, *cursor = t.delete_word_before_cursor(*buffer, *cursor)
	default:
		return false
	}
	t.redraw(*buffer, *cursor)
	return true
}

func (t *Terminal) handle_csi_escape(seq string, buffer *[]rune, cursor *int) {
	switch seq {
	case "A": // up
		t.handle_history_up(buffer, cursor)
	case "B": // down
		t.handle_history_down(buffer, cursor)
	case "C": // right
		if *cursor < len(*buffer) {
			*cursor++
		}
		t.redraw(*buffer, *cursor)
	case "D": // left
		if *cursor > 0 {
			*cursor--
		}
		t.redraw(*buffer, *cursor)
	case "1;3D", "1;9D", "1;5D", "5D": // alt/ctrl+left
		*cursor = t.move_word_left(*buffer, *cursor)
		t.redraw(*buffer, *cursor)
	case "1;3C", "1;9C", "1;5C", "5C": // alt/ctrl+right
		*cursor = t.move_word_right(*buffer, *cursor)
		t.redraw(*buffer, *cursor)
	case "1~", "7~": // home
		*cursor = 0
		t.redraw(*buffer, *cursor)
	case "4~", "8~": // end
		*cursor = len(*buffer)
		t.redraw(*buffer, *cursor)
	case "H": // home in some terminals
		*cursor = 0
		t.redraw(*buffer, *cursor)
	case "F": // end in some terminals
		*cursor = len(*buffer)
		t.redraw(*buffer, *cursor)
	case "3;3~", "3;5~", "3;6~": // alt/ctrl(+shift) delete / delete word
		*buffer = t.delete_word_after_cursor(*buffer, *cursor)
		t.redraw(*buffer, *cursor)
	case "3~": // delete
		if *cursor < len(*buffer) {
			*buffer = append((*buffer)[:*cursor], (*buffer)[*cursor+1:]...)
		}
		t.redraw(*buffer, *cursor)
	}
}

func (t *Terminal) history_push(line string) {
	line = strings.TrimSpace(line)
	if line == "" {
		return
	}
	if len(t.history) > 0 && t.history[len(t.history)-1] == line {
		return
	}
	t.history = append(t.history, line)
}

func (t *Terminal) redraw(buffer []rune, cursor int) {
	fmt.Fprint(t.out, "\r\033[2K")
	fmt.Fprint(t.out, t.prompt, string(buffer))
	if cursor <= 0 {
		fmt.Fprint(t.out, "\r")
		fmt.Fprint(t.out, t.prompt)
		return
	}
	fmt.Fprint(t.out, "\r\033[", len(t.prompt)+cursor, "C")
}

func (t *Terminal) clear_screen() {
	fmt.Fprint(t.out, "\033[2J\033[H")
}

func (t *Terminal) is_word_boundary(p []rune, pos int) bool {
	if pos < 0 || pos >= len(p) {
		return true
	}
	return unicode.IsSpace(p[pos])
}

func (t *Terminal) move_word_left(buffer []rune, cursor int) int {
	i := cursor
	for i > 0 && t.is_word_boundary(buffer, i-1) {
		i--
	}
	for i > 0 && !t.is_word_boundary(buffer, i-1) {
		i--
	}
	return i
}

func (t *Terminal) move_word_right(buffer []rune, cursor int) int {
	i := cursor
	for i < len(buffer) && t.is_word_boundary(buffer, i) {
		i++
	}
	for i < len(buffer) && !t.is_word_boundary(buffer, i) {
		i++
	}
	return i
}

func (t *Terminal) delete_word_before_cursor(buffer []rune, cursor int) ([]rune, int) {
	i := cursor
	for i > 0 && unicode.IsSpace(buffer[i-1]) {
		i--
	}
	for i > 0 && !unicode.IsSpace(buffer[i-1]) {
		i--
	}
	return append(buffer[:i], buffer[cursor:]...), i
}

func (t *Terminal) delete_word_after_cursor(buffer []rune, cursor int) []rune {
	i := cursor
	for i < len(buffer) && unicode.IsSpace(buffer[i]) {
		i++
	}
	for i < len(buffer) && !unicode.IsSpace(buffer[i]) {
		i++
	}
	return append(buffer[:cursor], buffer[i:]...)
}

func (t *Terminal) handle_history_up(buffer *[]rune, cursor *int) {
	if t.history_pos <= 0 {
		return
	}
	if t.history_pos == len(t.history) {
		t.pending_line = string(*buffer)
	}
	t.history_pos--
	*buffer = []rune(t.history[t.history_pos])
	*cursor = len(*buffer)
	t.redraw(*buffer, *cursor)
}

func (t *Terminal) handle_history_down(buffer *[]rune, cursor *int) {
	if t.history_pos >= len(t.history) {
		return
	}
	t.history_pos++
	if t.history_pos == len(t.history) {
		*buffer = []rune(t.pending_line)
	} else {
		*buffer = []rune(t.history[t.history_pos])
	}
	*cursor = len(*buffer)
	t.redraw(*buffer, *cursor)
}
