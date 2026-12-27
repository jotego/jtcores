package main

// prepare: everything a bench needs before compiling test.v
//   - the test data (functional, or timing/bus) in the output folder
//   - the microcode, generated with jtframe ucode into the output folder,
//     including z8002_cfg.vh (Z8002_UCODE_AW/DW/WORDS)
//   - z8002.uc copied to the parent of the output folder, the folder that
//     runs the simulation, where the ROM models load it

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

func (app *App) run_prepare() error {
	if len(app.args)<1 { return fmt.Errorf("prepare needs the bench name: func or timing") }
	out, e := filepath.Abs(app.outdir); if e!=nil { return e }
	app.outdir = out
	kind := app.args[0]
	app.args = app.args[1:]
	switch kind {
	case "func":
		e = app.run_func()
	case "timing":
		e = app.run_timing()
	default: return fmt.Errorf("unknown bench %s", kind)
	}
	if e!=nil { return e }
	if app.stub { return nil } // the stub needs no microcode
	return make_ucode(out)
}

// make_ucode runs jtframe ucode for the only YAML in modules/jtz8000/ucode
func make_ucode(out string) error {
	root := os.Getenv("JTROOT")
	if root=="" { return fmt.Errorf("JTROOT is not set") }
	yamls, _ := filepath.Glob(filepath.Join(root, "modules/jtz8000/ucode/*.yaml"))
	if len(yamls)!=1 {
		return fmt.Errorf("expecting one microcode YAML in modules/jtz8000/ucode, found %d. The RTL is not ready", len(yamls))
	}
	variant := strings.TrimSuffix(filepath.Base(yamls[0]), ".yaml")
	prefix := filepath.Join(out, variant)
	cmd := exec.Command("jtframe", "ucode", "jtz8000", variant, "--output", prefix)
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	e := cmd.Run(); if e!=nil { return fmt.Errorf("jtframe ucode failed: %w", e) }
	if _, e := os.Stat(prefix + "_cfg.vh"); e!=nil { return fmt.Errorf("jtframe ucode did not write %s_cfg.vh", prefix) }
	uc, e := os.ReadFile(prefix + ".uc"); if e!=nil { return e }
	return os.WriteFile(filepath.Join(filepath.Dir(out), variant+".uc"), uc, 0644)
}
