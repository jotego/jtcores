// jtz8000test generates the data for the jtz8000 functional, timing and bus benches.
//
//	jtz8000test func    [flags] [test names]   memory images and checks for ver/z8002/func
//	jtz8000test list    [flags]                test names (with -v: group and status)
//	jtz8000test summary [flags]                done/todo counts and form coverage
//	jtz8000test timing  [flags]                timing/bus data for ver/timing and ver/z8002/bus
//	jtz8000test prepare [flags] func|timing    data + microcode (z8002_cfg.vh, z8002.uc) for a bench
//
// Common flags: -tests tests.yaml -csv zilog_cycles.csv -cases cases.yaml -o outdir
package main

import (
	"flag"
	"fmt"
	"os"
	"path/filepath"
)

// App keeps the command line options
type App struct {
	tests, csv, cases, outdir string
	verbose, strict, stub     bool
	args                      []string
}

func main() {
	if len(os.Args)<2 { usage(); os.Exit(1) }
	app := &App{}
	e := app.parse(os.Args[2:]); if e!=nil { fail(e) }
	switch os.Args[1] {
	case "func": e = app.run_func()
	case "list": e = app.run_list()
	case "summary": e = app.run_summary()
	case "timing": e = app.run_timing()
	case "prepare": e = app.run_prepare()
	default: usage(); os.Exit(1)
	}
	if e!=nil { fail(e) }
}

func usage() {
	fmt.Fprintln(os.Stderr, "usage: jtz8000test func|list|summary|timing|prepare [-tests f] [-csv f] [-cases f] [-o dir] [-v] [-strict] [names]")
}

func fail(e error) {
	fmt.Fprintf(os.Stderr, "jtz8000test: %s\n", e.Error())
	os.Exit(1)
}

func (app *App) parse(args []string) error {
	root := os.Getenv("JTROOT")
	def := func(rel string) string {
		if root=="" { return "" }
		return filepath.Join(root, "modules/jtz8000", rel)
	}
	fl := flag.NewFlagSet("jtz8000test", flag.ContinueOnError)
	fl.StringVar(&app.tests, "tests", def("ver/z8002/tests.yaml"), "functional tests")
	fl.StringVar(&app.csv, "csv", def("ver/timing/zilog_cycles.csv"), "Zilog cycle table")
	fl.StringVar(&app.cases, "cases", def("ver/timing/cases.yaml"), "timing and bus cases")
	fl.StringVar(&app.outdir, "o", "gen", "output folder")
	fl.BoolVar(&app.verbose, "v", false, "verbose listing")
	fl.BoolVar(&app.strict, "strict", false, "fail when a form has no test")
	fl.BoolVar(&app.stub, "stub", false, "prepare: skip the microcode (bench self-test with the stub)")
	e := fl.Parse(args); if e!=nil { return e }
	app.args = fl.Args()
	return nil
}

func (app *App) load() (*Suite, []Row, *FormSet, error) {
	s, e := load_suite(app.tests); if e!=nil { return nil, nil, nil, e }
	rows, fs, e := load_oracle(app.csv); if e!=nil { return nil, nil, nil, e }
	_, e = s.done_forms(fs); if e!=nil { return nil, nil, nil, e }
	e = s.attach(fs); if e!=nil { return nil, nil, nil, e }
	return s, rows, fs, nil
}

func (app *App) run_func() error {
	s, _, fs, e := app.load(); if e!=nil { return e }
	if app.strict {
		missing, e := s.coverage(fs); if e!=nil { return e }
		if len(missing)>0 { return fmt.Errorf("%d forms have no test, run summary", len(missing)) }
	}
	sel, e := s.select_tests(app.args); if e!=nil { return e }
	return s.generate(app.outdir, sel)
}

func (app *App) run_list() error {
	s, e := load_suite(app.tests); if e!=nil { return e }
	for _, t := range s.tests {
		if app.verbose {
			fmt.Printf("%-24s %-8s %s\n", t.name, t.Group, t.Status)
		} else {
			fmt.Println(t.name)
		}
	}
	return nil
}

func (app *App) run_summary() error {
	s, _, fs, e := app.load(); if e!=nil { return e }
	txt, e := s.summary(fs); if e!=nil { return e }
	fmt.Print(txt)
	missing, e := s.coverage(fs); if e!=nil { return e }
	if app.strict && len(missing)>0 { return fmt.Errorf("%d forms have no test", len(missing)) }
	return nil
}

func (app *App) run_timing() error {
	s, rows, fs, e := app.load(); if e!=nil { return e }
	done, e := s.done_forms(fs); if e!=nil { return e }
	cf, e := load_cases(app.cases); if e!=nil { return e }
	if app.strict {
		missing, e := s.coverage(fs); if e!=nil { return e }
		if len(missing)>0 { return fmt.Errorf("%d forms have no test, run summary", len(missing)) }
	}
	tg := new_timing_gen(rows, fs, cf, done)
	tg.filter = app.args
	e = tg.generate(app.outdir); if e!=nil { return e }
	if len(tg.entries)==0 { return fmt.Errorf("no timing entry matches %v", app.args) }
	fmt.Print(tg.report())
	return nil
}
