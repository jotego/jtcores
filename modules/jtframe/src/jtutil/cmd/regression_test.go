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
