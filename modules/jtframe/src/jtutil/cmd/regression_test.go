/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import (
	"reflect"
	"testing"
)

func TestManualRegressionCores(t *testing.T) {
	cores, e := manual_regression_cores([]string{"cps1", "kiwi", "cps1"})
	if e != nil || !reflect.DeepEqual(cores, []string{"cps1", "kiwi"}) {
		t.Errorf("got %v, %v", cores, e)
	}
	if _, e = manual_regression_cores([]string{"cps1", "../kiwi"}); e == nil {
		t.Error("a path was accepted as a core name")
	}
}

func TestRegression_modes_are_exclusive(t *testing.T) {
	flags := regressionCmd.Flags()
	defer func() {
		regression_accept, regression_reject = nil, nil
		flags.Lookup("accept").Changed = false
		flags.Lookup("reject").Changed = false
	}()
	if e := flags.Parse([]string{"--accept", "x", "--reject", "y"}); e != nil {
		t.Fatal(e)
	}
	if e := regressionCmd.ValidateFlagGroups(); e == nil {
		t.Fatal("--accept and --reject were accepted together")
	}
}
