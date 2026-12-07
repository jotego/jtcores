/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package vcd

import (
	"bufio"
	"fmt"
	"os"
)

type LnFile struct {
	f           *os.File
	line        int // line count
	reset_line  int // line at which the file can be reset
	scn         *bufio.Scanner
	time        uint64
	fname       string
	offset      int64
	line_offset map[int]int64
	err         error
}

// Lines in VCD files can be long, for instance $var lines with many
// scopes or wide signals
const lnfile_max_line = 1 << 30

func (ln *LnFile) Open(fname string) error {
	var e error
	ln.f, e = os.Open(fname)
	if e != nil {
		return e
	}
	ln.fname = fname
	ln.make_scanner()
	return nil
}

func (ln *LnFile) make_scanner() {
	ln.new_scanner()
	ln.line = 0
	ln.offset = 0
	if ln.line_offset == nil {
		ln.line_offset = make(map[int]int64)
	}
	ln.line_offset[0] = 0
}

func (ln *LnFile) new_scanner() {
	ln.scn = bufio.NewScanner(ln.f)
	ln.scn.Buffer(make([]byte, 0, 64*1024), lnfile_max_line)
}

func (ln *LnFile) Scan() bool {
	if ln.scn.Scan() {
		if ln.line_offset == nil {
			ln.line_offset = make(map[int]int64)
		}
		line_offset := ln.offset
		txt := ln.scn.Text()
		ln.line++
		ln.line_offset[ln.line] = line_offset
		ln.offset += int64(len(txt) + 1)
		return true
	}
	if e := ln.scn.Err(); e != nil {
		ln.err = fmt.Errorf("%s: line %d: %w", ln.fname, ln.line+1, e)
	}
	return false
}

// Err returns the read error that ended scanning, if any. Scan stops at a
// read error, so callers check Err once they finish reading
func (ln *LnFile) Err() error {
	return ln.err
}

func (ln *LnFile) Close() {
	if ln.f != nil {
		ln.f.Close()
	}
}

func (ln *LnFile) SetResetLine() {
	ln.reset_line = ln.line
}

func (ln *LnFile) Reset() {
	if ln.f == nil {
		return
	}
	ln.f.Seek(0, 0)
	ln.time = 0
	ln.make_scanner()
	for ln.line != ln.reset_line && ln.Scan() {
	}
}

func (ln *LnFile) RewindTo(line int, time uint64) bool {
	if ln.f == nil {
		return ln.line == line
	}
	if ln.line == line {
		ln.time = time
		return true
	}
	offset, ok := ln.line_offset[line]
	if ok {
		ln.f.Seek(offset, 0)
		ln.new_scanner()
		ln.line = line - 1
		ln.offset = offset
		if line == 0 {
			ln.line = 0
			ln.time = time
			return true
		}
		ok = ln.Scan()
		ln.time = time
		return ok && ln.line == line
	}
	ln.f.Seek(0, 0)
	ln.time = time
	ln.make_scanner()
	for ln.line != line && ln.Scan() {
	}
	return ln.line == line
}

func (ln *LnFile) Time() uint64 {
	return ln.time
}

func (ln *LnFile) SetTime(t uint64) {
	ln.time = t
}

func (ln *LnFile) Line() int {
	return ln.line
}

func (ln *LnFile) Fname() string {
	return ln.fname
}

func (ln *LnFile) Text() string {
	return ln.scn.Text()
}
