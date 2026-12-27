/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package trace

import (
	"bufio"
	"fmt"
	"jtutil/vcd"
	"os"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/PaesslerAG/gval"
	"golang.org/x/term"

	"jtutil/lineedit"
)

// VCDPrompt provides an interactive shell for comparing VCD and MAME trace data.
const CMD_HELP = `
a,alias             links a MAME variable name with a signal name in the VCD
                    alias mame-name=vcd-name        declares an alias
                    alias clear                     deletes all aliases
                    alias -foo                      deletes the alias "foo"
c,concat,cat        concat two signals: concat main-signal appended-signal
b,browse            browse MAME trace values with cursor keys
d,diff              show differences between MAME and simulation at current time
ds,display          display simulation signals at current time
dt,display-trace    display MAME trace values around current time
f,frame #number     advances the simulation upto the given frame
g,go                compare MAME and simulation until a discrepancy cannot be resolved
?,help              produces this help screen
                    See man jtutil-trace for detailed command and signal notes.
h,hierarchy         shows the signal hierarchy in the simulation
i,ignore foo boo    ignores the given MAME variables in comparison. Shows the
                    list of ignored variables if called without names
s,scope             prints current scope or sets a new scope
kmax [newmax]       sets the maximum number of VCD cycles to advance before the
                    comparison is deemed bad.
save                saves current VCD/CSV offsets for session restore
restore              restores the last saved VCD/CSV offsets from .jtutil.toml
mask name FF        sets bit masks for signals. Bits set at 1 will be ignored.
match-vcd           advances the MAME trace until it matches the VCD data
match-trace         advances the VCD stream until it matches the MAME trace data
mt,mt-trace foo     advances the MAME trace until the given condition is met
                    start hex numbers with $ for comparison
mv,mv-vcd foo       advances the VCD stream until the given condition is met
o,option foo        sets processing options
    foo[=false/true]
    retry               when a difference is found, a step-trace is executed
                        if there are no differences, the comparison continues
    mame-lookahead=n    MAME states to search while recovering a mismatch
    vcd-lookahead=n     VCD states to search while recovering a mismatch
    merge-window=n      adjacent VCD states allowed to satisfy one MAME state
    color               highlights trace display changes
    table-width=n       trace display/browse table width (default 120)
    Options are saved in .jtutil.toml in the current folder
p,print             evaluates an expression. Use to test conditions
q,quit              quits the program
r,reset             rewinds VCD and trace inputs to the initial comparison point
.,source foo        executes the commands in the given file
s,step              forwards simulation by one relevant change
set vcd-name=value  alters the value of a simulation signal
st,step-trace       forwards MAME trace by one relevant change`

type VCDPrompt struct {
	Verbose          bool
	vcd              *vcd.LnFile
	trace            *TraceReader
	ss               vcd.VCDData
	mameAlias        mameAlias
	tokens           []string
	mame_st          *MAMEState
	fses             *os.File
	scn              lineedit.Source
	sources          []lineedit.Source
	cmp              Comparator
	sim_state        *SimState
	scope            string
	hier             *vcd.Hierarchy
	pcName           string
	reset_vcd        vcd_snapshot
	reset_trace_line int
	reset_trace_time uint64
}

// NewVCDPrompt returns a configured VCDPrompt for the supplied VCD/trace input.
func NewVCDPrompt(vcd *vcd.LnFile, trace *TraceReader, ss vcd.VCDData, mame_alias mameAlias) *VCDPrompt {
	return &VCDPrompt{
		vcd:       vcd,
		trace:     trace,
		ss:        ss,
		mameAlias: mame_alias,
	}
}

// Run starts the interactive REPL used to inspect and step through VCD/trace sync.
func (p *VCDPrompt) Run() error {
	fses, e := os.Create("trace.ses") // echo all session commands to a file
	if e != nil {
		return e
	}
	defer fses.Close()
	// Read from stdin initially
	p.sources = make([]lineedit.Source, 1)
	if term.IsTerminal(int(os.Stdin.Fd())) {
		p.sources[0] = lineedit.NewPromptSource(lineedit.NewTerminal(os.Stdin, os.Stdout, "> "))
	} else {
		p.sources[0] = lineedit.NewScannerSource(bufio.NewScanner(os.Stdin), nil)
	}
	p.fses = fses
	p.scn = p.sources[len(p.sources)-1]
	p.pcName = find_similar("pc", p.ss)
	p.cmp = NewComparator(p.ss, p.vcd, p.trace)
	p.cmp.verbose = p.Verbose
	if e := p.cmp.load_options(jtutil_config_name); e != nil {
		fmt.Println(e)
	}

	p.scope = p.find_common_scope()
	fmt.Printf("At scope %s\n", p.scope)
	p.hier = vcd.GenerateHierarchy(p.ss)
	p.mame_st = &MAMEState{alias: p.mameAlias, mask: make(NameValue)}
	p.sim_state = &SimState{data: p.ss}
	p.cmp.ignore = *new_bool_set(p.mame_st)
	p.set_reset_point()
	p.prompt_loop()
	fmt.Println()
	return nil
}

func (p *VCDPrompt) prompt_loop() {
	for {
		lt, ok, err := p.scn.ReadLine()
		if err != nil {
			fmt.Println(err)
			break
		}
		if !ok {
			if len(p.sources) > 1 {
				if e := p.scn.Close(); e != nil {
					fmt.Println(e)
				}
				p.sources = p.sources[0 : len(p.sources)-1]
				p.scn = p.sources[len(p.sources)-1]
				continue
			}
			break
		}
		fmt.Fprintln(p.fses, lt)
		if k := strings.Index(lt, "#"); k != -1 {
			lt = lt[0:k]
		}
		p.tokens = strings.Fields(lt)
		if len(p.tokens) == 0 {
			continue
		}
		if p.scn != p.sources[0] {
			fmt.Println(">", lt)
		} // echo if we are parsing a file
		if p.handle_command() {
			continue
		}
		return
	}
	fmt.Println()
}

func (p *VCDPrompt) handle_command() bool {
	switch p.tokens[0] {
	case "g", "go":
		p.cmp.search_diff(p.sim_state, p.mame_st)
	case "ds", "display":
		{
			p.display()
		}
	case "d", "diff":
		p.cmd_diff()
	case "dt", "display-trace":
		p.display_trace()
	case "b", "browse":
		p.browse_trace()
	case "a", "alias":
		p.alias_cmd()
	case "c", "concat":
		return p.concat_cmd()
	case "f", "frame":
		{
			if len(p.tokens) != 2 {
				fmt.Println("Wrong arguments. Use frame <number>")
				return true
			}
			limit, _ := strconv.ParseUint(p.tokens[1], 0, 64)
			p.mv_frame(limit)
		}
	case "h", "hierarchy":
		{
			fmt.Printf("VCD at line %d (time %d ns)\n", p.vcd.Line(), p.vcd.Time()/1000)
			p.hier.Dump("")
		}
	case "i", "ignore":
		return p.ignore_cmd()
	case "kmax":
		return p.kmax_cmd()
	case "mask":
		return p.mask_cmd()
	case "q", "quit":
		return false
	case "r", "reset":
		p.reset_cmd()
	case "scope":
		return p.scope_cmd()
	case "o", "option":
		return p.option_cmd()
	case "save":
		return p.save_session()
	case "restore":
		return p.restore_session()
	case "p", "print":
		return p.print_cmd()
	case "set":
		return p.set_cmd()
	case ".", "source":
		return p.source_cmd()
	case "s", "step":
		{
			p.cmp.nx_vcd_change(p.sim_state, p.mame_st.alias)
			p.cmd_diff()
		}
	case "st", "step-trace":
		{
			old_data := p.mame_st.data
			var good bool
			p.mame_st.data, good = p.cmp.nx_trace_change(p.mame_st)
			if good {
				p.mame_st.data.show_diff(old_data)
				p.cmd_diff()
			}
		}
	case "mv", "mv-vcd":
		{
			if len(p.tokens) == 1 {
				fmt.Printf("Use mvvcd signal=value")
				return true
			}
			expr := vcd.ReplaceHex(strings.Join(p.tokens[1:], ""))
			fmt.Println(expr)
			p.mv_vcd(expr)
		}
	case "mt", "mv-trace":
		return p.mv_trace_cmd()
	case "match-vcd":
		{ // moves the trace until it matches the VCD data
			if len(p.tokens) != 1 {
				fmt.Printf("match-vcd does not take arguments\n")
				return true
			}
			p.cmp.match_vcd(p.sim_state, p.mame_st)
		}
	case "match-trace":
		{ // moves the VCD until it matches MAME data
			if len(p.tokens) != 1 {
				fmt.Printf("match-trace does not take arguments\n")
				return true
			}
			p.cmp.match_trace(p.sim_state, p.mame_st, p.mameAlias)
		}
	case "?", "help":
		fmt.Println(CMD_HELP)
	default:
		fmt.Println("Unknown command ", p.tokens[0])
	}
	return true
}

func (p *VCDPrompt) concat_cmd() bool {
	if len(p.tokens) != 3 {
		fmt.Println("Wrong arguments. Use cat main-signal appended-signal")
		return true
	}

	p1 := p.ss.Get(p.tokens[1])
	p2 := p.ss.Get(p.tokens[2])
	if p1 == nil {
		fmt.Printf("Cannot find %s\n", p.tokens[1])
		return true
	}
	if p2 == nil {
		fmt.Printf("Cannot find %s\n", p.tokens[2])
		return true
	}
	p1.ConcatWith(p2)
	return true
}

func (p *VCDPrompt) ignore_cmd() bool {
	if p.mame_st.data == nil || len(p.mame_st.data) == 0 {
		fmt.Printf("Start running a trace first\n")
		return true
	}
	if len(p.tokens) == 1 {
		p.cmp.ignore.Dump()
	} else {
		p.cmp.ignore.Update(p.tokens[1:]...)
	}
	return true
}

func (p *VCDPrompt) kmax_cmd() bool {
	if len(p.tokens) == 1 {
		fmt.Printf("KMAX=%d\n", p.cmp.kmax)
		return true
	}
	if len(p.tokens) != 2 {
		fmt.Println("Wrong arguments. Use kmax <number>")
		return true
	}
	aux, _ := strconv.ParseUint(p.tokens[1], 0, 64)
	p.cmp.kmax = int(aux)
	if p.cmp.kmax < 2 {
		fmt.Printf("Setting KMAX to minimum (2)")
		p.cmp.kmax = 2
	}
	p.save_options()
	return true
}

func (p *VCDPrompt) mask_cmd() bool {
	if len(p.tokens) == 1 {
		if len(p.mame_st.mask) == 0 {
			fmt.Println("No masks defined")
		} else {
			for k, v := range p.mame_st.mask {
				fmt.Printf("%-10s %02X\n", k, v)
			}
		}
		return true
	}
	if len(p.tokens) != 3 {
		fmt.Println("Wrong arguments. Use mask <signal name> <hex mask>")
		fmt.Println("Use mask without arguments to show the current mask set")
		return true
	}
	mask, e := strconv.ParseUint(p.tokens[2], 16, 64)
	if e != nil {
		fmt.Println(e)
		return true
	}
	name := p.tokens[1]
	_, found := p.mame_st.data[name]
	if !found {
		fmt.Printf("Signal %s not found in MAME trace\n", name)
		return true
	}
	p.mame_st.mask[name] = mask
	return true
}

func (p *VCDPrompt) scope_cmd() bool {
	switch len(p.tokens) {
	case 1:
		fmt.Println(p.scope)
	case 2:
		{
			p.scope = p.tokens[1]
			fmt.Println(p.scope)
		}
	default:
		fmt.Println("Wrong number of arguments")
	}
	return true
}

func (p *VCDPrompt) option_cmd() bool {
	if len(p.tokens) == 1 {
		p.cmp.show_options()
		return true
	}
	if len(p.tokens) > 2 {
		fmt.Println("Too many options. Use: option foo[=true/false]")
		return true
	}
	e := p.cmp.set_option(p.tokens[1])
	p.print_error(e)
	if e == nil {
		p.save_options()
	}
	return true
}

func (p *VCDPrompt) save_options() {
	e := p.cmp.save_options(jtutil_config_name)
	if e != nil {
		fmt.Println(e)
	}
}

func (p *VCDPrompt) save_session() bool {
	if p.vcd == nil || p.trace == nil {
		fmt.Println("Missing input files")
		return true
	}
	vcd_mod_time, e := file_mod_time(p.vcd.Fname())
	if e != nil {
		fmt.Println(e)
		return true
	}
	trace_mod_time, e := file_mod_time(p.trace.Fname())
	if e != nil {
		fmt.Println(e)
		return true
	}
	state := trace_session_state{
		SavedAt:    time.Now().UnixNano(),
		VcdFile:    p.vcd.Fname(),
		CsvFile:    p.trace.Fname(),
		VcdLine:    p.vcd.Line(),
		CsvLine:    p.trace.Line(),
		VcdTime:    p.vcd.Time(),
		CsvTime:    p.trace.Time(),
		VcdModTime: vcd_mod_time,
		CsvModTime: trace_mod_time,
	}
	e = save_trace_session(jtutil_config_name, state)
	if e != nil {
		fmt.Println(e)
		return true
	}
	fmt.Printf("Session saved to %s\n", jtutil_config_name)
	return true
}

func (p *VCDPrompt) restore_session() bool {
	state, found, e := load_trace_session(jtutil_config_name)
	if e != nil {
		fmt.Println(e)
		return true
	}
	if !found {
		fmt.Println("No saved session in", jtutil_config_name)
		return true
	}
	p.warn_session_file_changes(state)
	if e := p.restore_vcd_session(state); e != nil {
		fmt.Println(e)
		return true
	}
	if e := p.restore_trace_session(state); e != nil {
		fmt.Println(e)
		return true
	}
	p.set_reset_point()
	p.cmp.last_missing = nil
	p.cmp.last_recovery = recovery_result{}
	if state.SavedAt == 0 {
		fmt.Println("Session restored")
	} else {
		fmt.Printf("Session restored (%s)\n", format_session_saved_at(state.SavedAt))
	}
	return true
}

func file_mod_time(fname string) (int64, error) {
	info, e := os.Stat(fname)
	if e != nil {
		return 0, e
	}
	return info.ModTime().UnixNano(), nil
}

func (p *VCDPrompt) warn_session_file_changes(state trace_session_state) {
	if state.VcdFile != p.vcd.Fname() {
		fmt.Printf("WARNING: saved VCD file %s differs from current %s\n", state.VcdFile, p.vcd.Fname())
	}
	if state.CsvFile != p.trace.Fname() {
		fmt.Printf("WARNING: saved CSV file %s differs from current %s\n", state.CsvFile, p.trace.Fname())
	}
	if state.VcdModTime != 0 {
		current, e := file_mod_time(state.VcdFile)
		if e != nil {
			fmt.Printf("WARNING: cannot check VCD modification time: %v\n", e)
		} else if current != state.VcdModTime {
			fmt.Printf("WARNING: VCD file changed since session save: %s -> %s\n",
				format_session_saved_at(state.VcdModTime),
				format_session_saved_at(current))
		}
	}
	if state.CsvModTime != 0 {
		current, e := file_mod_time(state.CsvFile)
		if e != nil {
			fmt.Printf("WARNING: cannot check CSV modification time: %v\n", e)
		} else if current != state.CsvModTime {
			fmt.Printf("WARNING: CSV file changed since session save: %s -> %s\n",
				format_session_saved_at(state.CsvModTime),
				format_session_saved_at(current))
		}
	}
}

func (p *VCDPrompt) restore_vcd_session(state trace_session_state) error {
	if !p.vcd.RewindTo(0, 0) {
		return fmt.Errorf("Cannot rewind VCD to line 0")
	}
	for p.vcd.Line() < state.VcdLine {
		if !p.vcd.Scan() {
			return fmt.Errorf("Cannot restore VCD to line %d", state.VcdLine)
		}
		line := p.vcd.Text()
		if line == "" {
			continue
		}
		if line[0] == '#' {
			time_stamp, e := strconv.ParseUint(line[1:], 10, 64)
			if e == nil {
				p.vcd.SetTime(time_stamp)
			}
			continue
		}
		parsed := vcd.ParseValue(line)
		if parsed.Ok {
			vcd.Assign(parsed, p.sim_state.data)
		}
	}
	p.vcd.SetTime(state.VcdTime)
	return nil
}

func (p *VCDPrompt) restore_trace_session(state trace_session_state) error {
	if !p.trace.RewindTo(state.CsvLine, state.CsvTime) {
		return fmt.Errorf("Cannot restore CSV to line %d", state.CsvLine)
	}
	if state.CsvLine <= 1 {
		p.mame_st.data = nil
		p.mame_st.asm = ""
		p.trace.previous = nil
		p.trace.SetTime(state.CsvTime)
		return nil
	}
	row, ok := p.trace.parse_line(p.trace.Text())
	if !ok {
		return fmt.Errorf("Cannot restore trace line %d", state.CsvLine)
	}
	p.trace.previous = copy_namevalue(row.Data)
	p.mame_st.data = copy_namevalue(row.Data)
	p.mame_st.asm = row.Asm
	p.trace.SetTime(state.CsvTime)
	return nil
}

func (p *VCDPrompt) set_reset_point() {
	p.reset_vcd = p.cmp.snapshot_vcd(p.sim_state, p.mameAlias)
	p.reset_trace_line = p.trace.Line()
	p.reset_trace_time = p.trace.Time()
}

func (p *VCDPrompt) reset_cmd() {
	p.cmp.restore_vcd(p.reset_vcd)
	p.trace.RewindTo(p.reset_trace_line, p.reset_trace_time)
	p.trace.SetTime(p.reset_trace_time)
	p.mame_st.data = nil
	p.mame_st.asm = ""
	p.cmp.last_missing = nil
	p.cmp.last_recovery = recovery_result{}
	fmt.Println("Trace comparison reset")
}

func (p *VCDPrompt) mv_trace(expr string) bool {
	l0 := p.trace.Line()
	old_data := p.mame_st.data
	if p.mame_st.data == nil || len(p.mame_st.data) == 0 {
		first, ok := p.trace.Next()
		if !ok {
			fmt.Println("Trace EOF")
			return false
		}
		p.mame_st.data = first.Data
		p.mame_st.asm = first.Asm
	}
	for {
		p.mame_st.data["line"] = uint64(p.trace.Line())
		v, e := gval.Evaluate(expr, p.mame_st.data)
		if e != nil {
			fmt.Println(e)
			break
		}
		f, fe := v.(bool)
		if fe {
			if f {
				fmt.Printf("Moved by %d lines\n", p.trace.Line()-l0)
				p.mame_st.data.show_diff(old_data)
				break
			}
		} else {
			fmt.Printf("Not a boolean expression\n")
			break
		}
		next, ok := p.trace.Next()
		if !ok {
			fmt.Println("Trace EOF")
			return false
		}
		p.mame_st.data = next.Data
		p.mame_st.asm = next.Asm
	}
	delete(p.mame_st.data, "line")
	return true
}

func (p *VCDPrompt) mv_frame(limit uint64) {
	var frame *vcd.VCDSignal
	for _, each := range p.sim_state.data {
		if each.Name == "frame_cnt" {
			frame = each
			break
		}
	}
	if p.sim_state.data == nil {
		fmt.Printf("frame_cnt signal not found in VCD\n")
		return
	}
	for frame.Value < limit && p.vcd.NextVCD(p.sim_state.data) {
	}
}

func (p *VCDPrompt) mv_vcd(expr string) bool {
	t0 := p.vcd.Time()
	newline := false
	for {
		value_map := vcd.HierValues(p.hier)
		value_map["line"] = uint64(p.vcd.Line())
		value_map["time"] = p.vcd.Time()
		// add signals in scope
		if p.scope != "" {
			for _, each := range p.sim_state.data {
				if each.Scope == p.scope {
					value_map[each.Name] = each.Value
				}
			}
		}
		v, e := gval.Evaluate(expr, value_map)
		if e != nil {
			fmt.Println(e)
			break
		}
		f, fe := v.(bool)
		if fe {
			if f {
				if newline {
					fmt.Println()
				}
				fmt.Printf("+ %s\n", vcd.FormatTime(p.vcd.Time()-t0))
				return true
			}
		} else {
			fmt.Printf("Not a boolean expression")
			return false
		}
		if !p.vcd.NextVCD(p.sim_state.data) {
			break
		}
		if p.vcd.Time()-t0 > 1000000000 { // 1ms
			fmt.Print(".")
			t0 = p.vcd.Time()
			newline = true
		}
	}
	if newline {
		fmt.Println()
	}
	fmt.Println("condition not found")
	return false
}

func (p *VCDPrompt) find_common_scope() string {
	scope := ""
	var tokens []string
	first := true
	for _, each := range p.ss {
		if first {
			scope = each.Scope
			if scope == "" {
				return ""
			}
			tokens = strings.Split(scope, ".")
			first = false
			continue
		}
		matched := false
		for k := len(tokens); k != 0; k-- {
			check := strings.Join(tokens[0:k], ".")
			check_len := len(check)
			if strings.HasPrefix(each.Scope, check) &&
				(len(each.Scope) == check_len ||
					(len(each.Scope) > check_len && each.Scope[check_len] == '.')) {
				scope = check
				tokens = strings.Split(scope, ".")
				matched = true
				break
			}
		}
		if !matched {
			return ""
		}
	}
	return scope
}

// t must be MAME-name=VCD-name
func (p *VCDPrompt) parse_alias(t []string) {
main_loop:
	for _, each := range t {
		if each[0] == '-' {
			// remove the alias
			delete(p.mame_st.alias, each[1:])
			continue
		}
		tokens := strings.Split(each, "=")
		if len(tokens) == 0 {
			continue
		}
		vcd_name := tokens[0]
		if len(tokens) == 2 {
			vcd_name = tokens[1]
		}
		for _, s := range p.ss {
			if s.Scope+"."+s.Name == vcd_name {
				p.mame_st.alias[tokens[0]] = s
				continue main_loop
			}
			if s.Name == vcd_name {
				p.mame_st.alias[tokens[0]] = s
			}
		}
		fmt.Printf("Cannot find VCD signal for %s\n", tokens[0])
	}
}

// display all signals, or only the ones with partial string matches in p.tokens[1:]
func (p *VCDPrompt) display() {
	fmt.Printf("Trace at line %d - VCD at line %d (time %s)\n",
		p.trace.Line(), p.vcd.Line(), vcd.FormatTime(p.vcd.Time()))
	sorted := make([]struct {
		full string
		p    *vcd.VCDSignal
	}, len(p.sim_state.data))
	k := 0
	for _, each := range p.sim_state.data {
		sorted[k].p = each
		sorted[k].full = each.FullName()
		k++
	}
	sort.Slice(sorted, func(i, j int) bool { return strings.Compare(sorted[i].full, sorted[j].full) < 0 })
	var t []string
	if len(p.tokens) > 1 {
		t = p.tokens[1:]
	}
	for _, each := range sorted {
		print := t == nil
		if !print {
			for _, k := range t {
				if strings.Index(each.full, k) != -1 {
					print = true
					break
				}
			}
		}
		if print {
			each.p.Dump()
		}
	}
}

func (p *VCDPrompt) print_cmd() bool {
	value_map := vcd.HierValues(p.hier)
	expr := vcd.ReplaceHex(strings.Join(p.tokens[1:], ""))
	v, e := gval.Evaluate(expr, value_map)
	if e != nil {
		fmt.Println(e)
		return true
	}
	fmt.Printf("%s=%X\n", expr, v)
	return true
}

func (p *VCDPrompt) set_cmd() bool {
	if len(p.tokens) == 1 {
		fmt.Println("Use set vcd-name=value ...")
		return true
	}
	for k := 1; k < len(p.tokens); k++ {
		vcd.SetSignal(p.tokens[k], p.hier)
	}
	return true
}

func (p *VCDPrompt) source_cmd() bool {
	if len(p.tokens) == 1 {
		fmt.Println("Use `source filename`")
		return true
	}
	f, e := os.Open(p.tokens[1])
	if e != nil {
		fmt.Println(e)
		return true
	}
	p.scn = lineedit.NewScannerSource(bufio.NewScanner(f), f)
	p.sources = append(p.sources, p.scn)
	return true
}

func (p *VCDPrompt) mv_trace_cmd() bool {
	if len(p.tokens) == 1 {
		fmt.Printf("Use mvtrace signal=value")
		return true
	}
	expr := vcd.ReplaceHex(strings.Join(p.tokens[1:], ""))
	fmt.Println(expr)
	if !p.mv_trace(expr) {
		return false
	} // EOF
	return true
}

func (p *VCDPrompt) cmd_diff() {
	if p.cmp.diff(p.mame_st, fmt.Sprintf("trace at %d - vcd time %s", p.trace.Line(), vcd.FormatTime(p.vcd.Time())), true) == 0 {
		fmt.Printf("No differences\n")
	} else {
		extra := func(m, s, f string) {
			mame_pc, _ := p.mame_st.data[m]
			sig := p.ss.Get(s)
			var vcd_pc uint64
			if sig != nil {
				vcd_pc = sig.Value
			}
			if mame_pc != 0 || vcd_pc != 0 {
				fmt.Printf("\t%s="+f+" <-> "+f+"\n", m, mame_pc, vcd_pc)
			}
		}
		extra("PC", p.pcName, "%X")
		extra("frame_cnt", "TOP.game_test.frame_cnt", "'d%d")
	}
}

func (p *VCDPrompt) alias_cmd() {
	if len(p.tokens) == 1 {
		for k, each := range p.mame_st.alias {
			fmt.Printf("%s -> %s.%s\n", k, each.Scope, each.Name)
		}
		fmt.Printf("\nUse alias clear to delete all aliases\n")
		fmt.Printf("Use alias mame-name=vcd-name to declare a new alias")
		fmt.Printf("Use alias -name to delete one alias\n")
		return
	}
	if p.tokens[1] == "clear" {
		p.mame_st.alias = make(mameAlias)
	} else {
		p.parse_alias(p.tokens[1:])
	}
}

func (p *VCDPrompt) display_trace() {
	new_trace_display(p.trace, p.cmp.color, p.cmp.table_width).print()
}

func (p *VCDPrompt) browse_trace() {
	new_trace_browser(p.trace, p.cmp.color, p.cmp.table_width, os.Stdin, os.Stdout).run()
}

func (p *VCDPrompt) print_error(e error) {
	if e == nil {
		return
	}
	fmt.Println(e)
}
