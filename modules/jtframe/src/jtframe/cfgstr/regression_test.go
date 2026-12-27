/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cfgstr

import (
	"os"
	"testing"
)

func Test_regression_macro_explicit_undef(t *testing.T) {
	if os.Getenv("JTROOT") == "" || os.Getenv("JTFRAME") == "" {
		t.Fatal("source setprj.sh before testing macro resolution")
	}
	cfg := Config{Core: "circus", Target: "mister"}
	def, e := cfg.prepare_macros()
	if e != nil {
		t.Fatal(e)
	}
	if _, found := def["JTFRAME_REGRESSION"]; !found {
		t.Fatal("normal full-HDMI target should export JTFRAME_REGRESSION")
	}
	cfg.Discard = []string{"JTFRAME_REGRESSION"}
	def, _ = cfg.prepare_macros()
	if _, found := def["JTFRAME_REGRESSION"]; found {
		t.Fatal("explicit cfgstr --undef must remove the target default")
	}
}
