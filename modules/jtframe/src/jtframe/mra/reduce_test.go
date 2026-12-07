/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"strings"
	"testing"
)

const reduce_test_xml = `<mame build="0.280">
	<machine name="a" sourcefile="sega/segas16b.cpp">
		<description>A</description>
	</machine>
	<machine name="b" sourcefile="capcom/cps1.cpp">
		<description>B</description>
	</machine>
	<machine name="c" sourcefile>
	</machine>
</mame>`

// The reduced XML keeps the machines that Extract would parse, and a
// pattern matches the whole file name
func Test_filter_matches_like_extract(t *testing.T) {
	var out strings.Builder
	if e := filter(strings.NewReader(reduce_test_xml), &out, []string{`segas16b?\.cpp`}); e != nil {
		t.Fatal(e)
	}
	got := out.String()
	if !strings.Contains(got, `name="a"`) {
		t.Errorf("segas16b.cpp was dropped:\n%s", got)
	}
	if strings.Contains(got, `name="b"`) || strings.Contains(got, `name="c"`) {
		t.Errorf("unrelated machines kept:\n%s", got)
	}
	if !match_sourcefile([]string{`segas16b?\.cpp`}, "sega/segas16b.cpp") {
		t.Error("Extract does not match segas16b.cpp")
	}
	if match_sourcefile([]string{"sf.cpp"}, "sega/ssf.cpp") {
		t.Error("sf.cpp matches ssf.cpp")
	}
}
