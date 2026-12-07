/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-11-2026 */

package ucode

import (
	"fmt"
	"strconv"
	"strings"
)

type path_result struct {
	label       string
	steps       int
	terminal    bool // ended by an end token, not by ret
	used_ext    bool // went through a dynamic or conditional jump, or a rep loop
	var_rep     bool // a loop count came from an operand
	zero_rep    bool // that operand can be zero (rep.zero is set and the load is not operand1)
	first_start int
	first_use   int // first use of captured data before any read in the path
	busy_tail   int // steps the next path must wait before starting a transaction
	cap_tail    int // steps before the next path may use data captured here
	errs        []string
}

type walker struct {
	chk        *checker
	root       *check_root
	trial      int
	out        *[]path_result
	forks      *fork_count
	ua, base   int
	t          int
	stack      []int // logical return addresses
	bases      []int
	phys       []int // what the JSR_DEPTH-entry return storage holds
	cnt        int
	loaded     bool
	rep_begin  int
	last_start int
	last_end   int // first step after the transaction in flight
	last_read  int
	last_cap   int // capture step of the latest read
	labels     []string
	misaligned []int
	res        path_result
}

type step_info struct {
	jsr, cond                                 string
	start, read, use, end, rbegin, rend, load bool
	length, capture                           int // of the transaction this line starts
}

type fork_count struct {
	n      int
	capped bool
}

func (chk *checker) walk(r *check_root, trial int) []path_result {
	out := []path_result{}
	w := &walker{chk: chk, root: r, trial: trial, out: &out, forks: &fork_count{n: 1}}
	if r.proc && !r.entry {
		// a called procedure: its caller's return address is in the return storage
		w.stack, w.bases, w.phys = []int{-1}, []int{-1}, []int{-1}
	}
	w.ua = r.ua
	w.base = r.ua - r.ua%chk.desc.Cfg.EntryLen
	w.res.first_start, w.res.first_use = -1, -1
	w.last_start, w.last_read, w.rep_begin = -1, -1, -1
	w.run()
	return out
}

func (w *walker) clone() *walker {
	c := *w
	c.stack = append([]int{}, w.stack...)
	c.bases = append([]int{}, w.bases...)
	c.phys = append([]int{}, w.phys...)
	c.labels = append([]string{}, w.labels...)
	c.misaligned = append([]int{}, w.misaligned...)
	c.res.errs = append([]string{}, w.res.errs...)
	return &c
}

func (w *walker) fail(f string, args ...any) {
	w.res.errs = append(w.res.errs, fmt.Sprintf("step %d: ", w.t)+fmt.Sprintf(f, args...))
}

// abort ends the path with an error
func (w *walker) abort(f string, args ...any) bool {
	w.fail(f, args...)
	w.res.label = make_label(w.labels)
	*w.out = append(*w.out, w.res)
	return true
}

func (w *walker) run() {
	for !w.step() {
	}
}

// step runs one microcode line and returns true when the path is over
func (w *walker) step() bool {
	if w.t >= max_path_steps {
		return w.abort("the path does not end")
	}
	if w.ua < 0 || w.ua >= len(w.chk.code) {
		return w.abort("microcode address %X out of range", w.ua)
	}
	info, e := w.parse_line()
	if e != "" {
		return w.abort("%s", e)
	}
	w.bus(info)
	if info.rbegin {
		if w.rep_begin >= 0 && w.rep_begin != w.ua {
			return w.abort("nested rep blocks are not supported")
		}
		w.rep_begin = w.ua
		w.res.used_ext = true
	}
	if info.cond == "" {
		return w.control(info, true)
	}
	w.res.used_ext = true
	cond := w.chk.conds[info.cond]
	if strings.EqualFold(info.cond, w.chk.desc.Cfg.Rep.Zero) {
		if !w.loaded {
			return w.abort("rep.zero condition %s before a counter load", cond.Name)
		}
		return w.control(info, w.cnt == 0)
	}
	w.forks.n++
	if w.forks.n > max_forks {
		if w.forks.capped {
			return true
		} // reported once
		w.forks.capped = true
		return w.abort("more than %d conditional paths", max_forks)
	}
	c := w.clone()
	c.labels = append(c.labels, cond.Alt)
	if !c.control(info, true) {
		c.run()
	}
	w.labels = append(w.labels, cond.Else)
	return w.control(info, false)
}

func (w *walker) parse_line() (step_info, string) {
	var info step_info
	tok := w.chk.tok
	for tk := range strings.FieldsSeq(w.chk.code[w.ua]) {
		role := tok[tk]
		info.end = info.end || role&role_end != 0
		info.start = info.start || role&role_start != 0
		info.read = info.read || role&role_read != 0
		info.use = info.use || role&role_use != 0
		info.rbegin = info.rbegin || role&role_begin != 0
		info.rend = info.rend || role&role_repend != 0
		if role&role_load != 0 {
			w.load(tk)
			info.load = true
		}
		if role&role_start != 0 {
			length, capture := bus_kind(w.chk, tk)
			info.length, info.capture = max(info.length, length), capture
		}
		if strings.HasSuffix(tk, "_JSR") {
			if info.jsr != "" {
				return info, "more than one jsr in " + w.chk.code[w.ua]
			}
			info.jsr = strings.TrimSuffix(tk, "_JSR")
		}
		if before, ok := strings.CutSuffix(tk, "_IF"); ok {
			info.cond = before
			if w.chk.conds[info.cond] == nil {
				return info, "unknown condition " + tk
			}
		}
	}
	if info.cond != "" && info.jsr == "" {
		return info, "a condition needs a jsr on the same line"
	}
	if info.end && (info.jsr != "" || info.cond != "") {
		return info, "an end token cannot share its line with a jsr or a condition"
	}
	if info.load && info.cond != "" && strings.EqualFold(info.cond, w.chk.desc.Cfg.Rep.Zero) {
		return info, "the rep.zero test cannot share its line with the counter load"
	}
	if info.rend && info.jsr != "" {
		return info, "a rep end step cannot also jsr"
	}
	return info, ""
}

func (chk *checker) align() int {
	if a := chk.desc.Cfg.Bus.Align; a > 0 {
		return a
	}
	return chk.k
}

func bus_kind(chk *checker, tk string) (int, int) {
	if kind, f := chk.kinds[tk]; f {
		return kind.Length, kind.Capture
	}
	return chk.desc.Cfg.Bus.Length, chk.desc.Cfg.Bus.Capture
}

func (w *walker) bus(info step_info) {
	if info.use {
		if w.last_read < 0 {
			if w.res.first_use < 0 {
				w.res.first_use = w.t
			}
		} else if w.t <= w.last_read+w.last_cap {
			w.fail("captured data used %d steps after the latest read (step %d), before the capture step (%d)",
				w.t-w.last_read, w.last_read, w.last_cap)
		}
	}
	if !info.start {
		return
	}
	if w.last_start >= 0 && w.t < w.last_end {
		w.fail("bus transaction starts while the one from step %d is in flight (length %d)", w.last_start, w.last_end-w.last_start)
	}
	if w.t%w.chk.align() != 0 {
		w.misaligned = append(w.misaligned, w.t)
	}
	w.last_start, w.last_end = w.t, w.t+info.length
	if w.res.first_start < 0 {
		w.res.first_start = w.t
	}
	if info.read {
		w.last_read, w.last_cap = w.t, info.capture
	}
}

// control moves to the next line. jump is false when a condition blocks the jsr
func (w *walker) control(info step_info, jump bool) bool {
	elen := w.chk.desc.Cfg.EntryLen
	next := w.ua + 1
	if info.rend {
		if w.rep_begin < 0 {
			return w.abort("rep end without a rep begin")
		}
		if w.rep_begin-w.rep_begin%elen != w.ua-w.ua%elen {
			return w.abort("rep block crosses microcode entries")
		}
		if !w.loaded {
			return w.abort("rep loop without a counter load")
		}
		w.cnt--
		if w.cnt > 0 {
			next = w.rep_begin
		} else {
			w.rep_begin, w.loaded = -1, false
		}
	}
	if info.end {
		w.finish(true)
		return true
	}
	if info.jsr == "RET" && jump {
		if len(w.stack) == 0 {
			if w.root.proc {
				w.finish(false)
				return true
			}
			return w.abort("ret without a calling jsr")
		}
		next = w.stack[len(w.stack)-1]
		w.base = w.bases[len(w.bases)-1]
		w.stack, w.bases = w.stack[:len(w.stack)-1], w.bases[:len(w.bases)-1]
		if len(w.phys) == 0 || w.phys[len(w.phys)-1] != next {
			return w.abort("ret cannot return to its caller: the return storage (jsr_depth %d) dropped it", w.chk.desc.jsr_depth())
		}
		w.phys = w.phys[:len(w.phys)-1]
		if next < 0 {
			w.finish(false)
			return true
		} // the caller of a called procedure
		if next-w.base >= elen {
			return w.abort("the jsr returns past the end of its entry")
		}
		w.ua = next
		w.t++
		return false
	}
	if info.jsr != "" && info.jsr != "RET" && jump {
		target, e := w.resolve(info.jsr)
		if e != "" {
			return w.abort("%s", e)
		}
		w.stack, w.bases = append(w.stack, next), append(w.bases, w.base)
		w.phys = append(w.phys, next)
		if len(w.phys) > w.chk.desc.jsr_depth() {
			w.phys = w.phys[1:]
		} // the oldest return is lost
		w.ua = target * elen
		w.base = w.ua
		w.t++
		return false
	}
	if next-w.base >= elen || next < w.base {
		return w.abort("the path runs past the end of its microcode entry without an end token, jsr or ret")
	}
	w.ua = next
	w.t++
	return false
}

func (w *walker) load(tk string) {
	rep := &w.chk.desc.Cfg.Rep
	val := strings.TrimSuffix(tk, "_"+strings.ToUpper(rep.Field))
	for k, v := range rep.Load {
		if !strings.EqualFold(k, val) {
			continue
		}
		n, e := strconv.Atoi(v)
		if e != nil {
			n = w.trial
			w.res.var_rep = true
			if strings.EqualFold(v, "operand1") {
				n = max(n, 1) // the RTL loads max(n,1): n=0 takes as long as n=1
			} else if rep.Zero != "" {
				w.res.zero_rep = true
			}
		}
		w.cnt, w.loaded = n, true
		w.res.used_ext = true
	}
}

// resolve gives the entry of a jsr target, or an error message
func (w *walker) resolve(name string) (int, string) {
	desc := w.chk.desc
	proc := name
	if desc.dec != nil {
		if j, f := desc.dec.jumps[name]; f {
			w.res.used_ext = true
			if w.root.mode == "" {
				return 0, fmt.Sprintf("dynamic jump %s outside a mode context. Declare cycles per mode", name)
			}
			p, f := j.Procs[w.root.mode]
			if !f {
				return 0, fmt.Sprintf("dynamic jump %s has no procedure for mode %s", name, w.root.mode)
			}
			proc = p
		}
	}
	k := desc.find_proc(proc)
	if k < 0 {
		return 0, "cannot find procedure " + proc
	}
	start := desc.Chunks[k].Start
	if start < 0 && strings.EqualFold(proc, desc.Cfg.BusError) {
		start = desc.berr_entry
	}
	if start < 0 {
		return 0, "procedure " + proc + " has no fixed entry"
	}
	return start, ""
}

func (w *walker) finish(terminal bool) {
	w.res.steps, w.res.terminal = w.t+1, terminal
	w.res.label = make_label(w.labels)
	if w.last_start >= 0 {
		w.res.busy_tail = max(0, w.last_end-w.t-1)
	}
	if w.last_read >= 0 {
		w.res.cap_tail = max(0, w.last_read+w.last_cap-w.t)
	}
	if w.root.entry {
		for _, t := range w.misaligned {
			w.res.errs = append(w.res.errs, fmt.Sprintf("step %d: bus transaction is not aligned to the cycle", t))
		}
	}
	if align := w.chk.align(); w.root.entry && terminal && w.res.steps%align != 0 {
		w.res.errs = append(w.res.errs, fmt.Sprintf("the path costs %d steps, not a multiple of the bus alignment (%d)", w.res.steps, align))
	}
	*w.out = append(*w.out, w.res)
}
