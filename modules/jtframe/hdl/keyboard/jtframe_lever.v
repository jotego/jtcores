/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Turns one joystick button into a two-position lever, such as a gear
// shifter (JTFRAME_LEVER). All signals are active low, like the joystick
// bits they replace: lever_n high is the rest position (low gear).
// hold=0 Toggle: each press flips the lever. Presses are sampled once
//                per frame (rising edge of vs), which also filters bounces.
// hold=1 Hold:   the lever follows the button: rest while released.
// The lever is at rest after reset and while in Hold mode. A button held
// through reset does not flip it; it must be released and pressed again.

module jtframe_lever #(parameter
    W = 4               // players
)(
    input              rst,
    input              clk,
    input              vs,
    input              hold,
    input      [W-1:0] btn_n,
    output     [W-1:0] lever_n
);

reg  [W-1:0] flip, press_l;
wire [W-1:0] press;
reg          vs_l;

assign press   = ~btn_n;
assign lever_n = hold ? btn_n : ~flip;

always @(posedge clk) begin
    vs_l <= vs;
    if( rst || hold ) begin
        flip    <= 0;
        press_l <= {W{1'b1}};
    end else if( vs && !vs_l ) begin
        press_l <= press;
        flip    <= flip ^ (press & ~press_l);
    end
end

endmodule
