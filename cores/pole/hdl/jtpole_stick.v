/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-11-2026 */

// Analogue stick steering, not on the PCB. sub1 reads this word at 7FFE,
// an address its ROM sockets leave empty. A ROM patch in cfg/mame2mra.toml
// makes the heading routine read it once per frame:
//   bit 15    original steering (Steering DIP switch on Spinner). The
//             routine then runs the original code: the heading follows the
//             changes of the wheel count. The empty socket reads FFFF, so
//             the patched ROM keeps the original steering without this word
//   bits 7-0  heading (825C in sub1 RAM), signed. With bit 15 low the
//             routine stores it as is (clamped to +-127), so the stick sets
//             the car heading directly
// Right is a negative heading, as a wheel count going up. Stick values
// within +-DZ give a straight heading. Beyond the dead zone the heading grows
// with the square of the stick, d*d*37/4096 for d steps past the dead zone,
// up to 127, so small moves near the centre steer gently while the sharpest
// curves (heading 113) need about 91% of the stick.

module jtpole_stick #(parameter
    DZ = 4                  // dead zone
)(
    input             clk,
    input             spinner,  // original steering selected
    input      [ 7:0] ana_x,    // stick X, 2's complement, right positive
    output reg [15:0] dout
);

localparam signed [7:0] DZS = DZ;

wire signed [7:0] ana_s;
wire        [7:0] d, mag, head;
wire       [19:0] sq;

assign ana_s = ana_x;
assign d     = ana_s >  DZS ? ana_s - DZS :
               ana_s < -DZS ? -(ana_s + DZS) : 8'd0;
assign sq    = {12'd0,d} * {12'd0,d} * 20'd37;
assign mag   = sq[19:12] > 8'd127 ? 8'd127 : sq[19:12];
assign head  = ana_s[7] ? mag : -mag;

always @(posedge clk) dout <= { spinner, 7'd0, head };

endmodule
