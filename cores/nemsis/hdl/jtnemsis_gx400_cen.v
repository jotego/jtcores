/*
	This file is derived from JTFRAME.
	JTFRAME program is free software: you can redistribute it and/or modify
	it under the terms of the GNU General Public License as published by
	the Free Software Foundation, either version 3 of the License, or
	(at your option) any later version.

	JTFRAME program is distributed in the hope that it will be useful,
	but WITHOUT ANY WARRANTY; without even the implied warranty of
	MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
	GNU General Public License for more details.

	You should have received a copy of the GNU General Public License
	along with JTFRAME.  If not, see <http://www.gnu.org/licenses/>.

	Author: Jose Tejada Gomez. Twitter:  @topapate
	Author: Olivier Scherler.  Mastodon: @oscherler@tooting.ch
	Version: 1.0
	Date: 15-02-2022
// SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
// JTCORES project edits: 2026-11-08.
*/

//================================================================================
//  Clock-Enable Generator for GX400
//================================================================================

// Generates clock enable signals for GX400
// 
// MiSTer with jtframe has a 48 MHz main clock and expects a 6 MHz clock enable
// for the pixel clock and a 12 MHz clock enable for HDMI.
// 
// The main GX400 oscillator is at 18.432 MHz. The main CPU takes half of that, 9.216 MHz.
// Therefore if we generate 12 MHz (48 div 4), 9 MHz (48 x 3 div 16), and 6 MHz (48 div 8)
// from the main MiSTer clock, which we push up by 2.4% to 49.152 MHz, then we get an
// accurate 9.216 MHz main clock and 6.144 MHz pixel clock.
// 
// The main audio oscillator is at 14.318 MHz, and is immediately divided by 4, which
// is 3.5795 MHz, for the K5289. It is further divided by 2 (1.78975 MHz) for the Z80
// and AY3-8910s, and again by 32 for the LS393 counter on AY3-8910 8E. Therefore,
// 3.5795 MHz can be generated from 49.152 MHz by dividing it by 13.7315, which is
// approximated by the fraction 563/41 = 13.7317073171.
// 
// https://www.bee-man.us/math/fraction_approximation.htm

/*
https://wavedrom.com/editor.html
With GX400_ADJUSTED_PLL:

{ signal: [
  { name: 'clk48', wave: 'p................................................' },
  {},
  { name: 'cen12', wave: '010..10..10..10..10..10..10..10..10..10..10..10..' },
  { name: 'cen6',  wave: '010......10......10......10......10......10......' },
  { name: 'cen9',  wave: '010....10...10...10....10...10...10....10...10...' },
] }
*/

module jtnemsis_gx400_cen(
    input  rst,
    input  clk,     // 48 MHz
    input  cen_6,

    output cen_6b,
    output clk6
);

reg  [2:0] clk6_holder = 3'b0;

assign clk6          = ~(clk6_holder > 3'd4);
assign cen_6b        = clk6_holder == 3'd4;

always @(posedge clk) begin
    if (rst || cen_6) begin
        clk6_holder <= 3'b0;
    end else begin
        clk6_holder <= clk6_holder + 3'b1;
    end
end

endmodule
