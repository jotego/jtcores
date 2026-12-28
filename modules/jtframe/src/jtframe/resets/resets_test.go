/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-12-2026 */

package resets

import (
	"testing"
)

const game_header = "module jttest_game(\n    `include \"jtframe_game_ports.inc\"\n);\n"

func Test_scan(t *testing.T) {
	all_tests := []struct {
		name, source string
		sdram96      bool
		want         []string
	}{
		{name: "clk48 reset on clk24",
			source: game_header + "jtdd2_sound u_sound(\n    .clk ( clk24 ),\n    .rst ( rst ),\n    .H8 ( H8 )\n);",
			want:   []string{"cores:4: jtdd2_sound runs on clk24 but its port rst gets rst"}},
		{name: "same domain",
			source: game_header + "jtdd2_sound u_sound( .rst( rst24 ), .clk( clk24 ) );"},
		{name: "main clock and its named copy",
			source: game_header + "jta u_a( .rst( rst ), .clk( clk48 ) ); jtb u_b( .rst( rst48 ), .clk( clk ) );"},
		{name: "main clock at 96 MHz", sdram96: true,
			source: game_header + "jta u_a( .rst( rst96 ), .clk( clk ) );"},
		{name: "clk48 is not the main clock", sdram96: true,
			source: game_header + "jta u_a( .rst( rst ), .clk( clk48 ), .clk_rom( clk ) );",
			want:   []string{"cores:4: jta runs on clk48 but its port rst gets rst"}},
		{name: "second domain of a block",
			source: game_header + "jta u_a( .rst( rst ), .clk( clk ), .rst24( rst ), .clk24( clk24 ) );",
			want:   []string{"cores:4: jta runs on clk24 but its port rst24 gets rst"}},
		{name: "ports paired by name",
			source: game_header + "jta u_a( .rst( rst24 ), .clk( clk24 ), .rst_cpu( rst ), .clk_cpu( clk ) );"},
		{name: "inverted reset",
			source: game_header + "jta u_a( .reset_n( ~rst ), .clk( clk24 ) );",
			want:   []string{"cores:4: jta runs on clk24 but its port reset_n gets rst"}},
		{name: "parameters",
			source: game_header + "jta #(.W(2),.F(\"a\"))\nu_a( .rst( rst ), .clk( clk24 ) );",
			want:   []string{"cores:4: jta runs on clk24 but its port rst gets rst"}},
		{name: "after another instance",
			source: game_header + "jta u_a( .rst( rst ), .clk( clk ) );\njtb u_b( .rst( rst ), .clk( clk24 ) );",
			want:   []string{"cores:5: jtb runs on clk24 but its port rst gets rst"}},
		{name: "commented out",
			source: game_header + "/* jta u_a( .rst( rst ), .clk( clk24 ) ); */ // jtb u_b( .rst( rst ), .clk( clk24 ) );"},
		{name: "submodule without the right reset",
			source: "module jttest_video( input rst, clk24 ); jta u_a( .rst( rst ), .clk( clk24 ) );"},
		{name: "submodule with the right reset",
			source: "module jttest_main( input rst, rst24, clk24 ); jta u_a( .rst( rst ), .clk( clk24 ) );",
			want:   []string{"cores:1: jta runs on clk24 but its port rst gets rst"}},
		{name: "port list shared by two headers",
			source: game_header + "`ifdef A\njta #(.W(1)) u_a(\n`else\njtb u_a(\n`endif\n.rst( rst ), .clk( clk24 ) );\njtc u_c( .rst( rst ), .clk( clk24 ) );",
			want: []string{"cores:7: jtb runs on clk24 but its port rst gets rst",
				"cores:10: jtc runs on clk24 but its port rst gets rst"}},
		{name: "unbalanced parentheses",
			source: game_header + "jta u_a( .d( (a ), .rst( rst ), .clk( clk ) );\njtb u_b( .rst( rst ), .clk( clk24 ) );",
			want:   []string{"cores:5: jtb runs on clk24 but its port rst gets rst"}},
		{name: "comment and parenthesis marks in a string",
			source: game_header + "jta #(.F(\"a//b)\")) u_a( .rst( rst ), .clk( clk24 ) );",
			want:   []string{"cores:4: jta runs on clk24 but its port rst gets rst"}},
		{name: "directive after the header",
			source: game_header + "jta u_a(\n`endif\n.rst( rst ), .clk( clk24 ) );",
			want:   []string{"cores:4: jta runs on clk24 but its port rst gets rst"}},
		{name: "derived reset",
			source: game_header + "jta u_a( .rst( rst_snd ), .clk( clk24 ) );"},
	}
	for _, test := range all_tests {
		t.Run(test.name, func(t *testing.T) {
			found := scan(test.source, test.sdram96)
			if len(found) != len(test.want) {
				t.Fatalf("got %v, want %v", found, test.want)
			}
			for k := range found {
				found[k].File = "cores"
				if found[k].String() != test.want[k] {
					t.Errorf("got %q, want %q", found[k], test.want[k])
				}
			}
		})
	}
}

func Test_apply_exceptions(t *testing.T) {
	x := exceptions[0]
	known := Crossing{Module: x.module, Clock: x.clock, Reset: x.reset}
	other := Crossing{Module: "jtother", Clock: x.clock, Reset: x.reset}
	bad, e := apply_exceptions(x.core, []Crossing{known, other})
	if e != nil || len(bad) != 1 || bad[0] != other {
		t.Errorf("got %v and error %v, want only %v", bad, e, other)
	}
	if _, e = apply_exceptions(x.core, nil); e == nil {
		t.Error("an unused exception must be reported")
	}
	bad, e = apply_exceptions("other", []Crossing{known})
	if e != nil || len(bad) != 1 {
		t.Errorf("an exception must only apply to its core, got %v and error %v", bad, e)
	}
}
