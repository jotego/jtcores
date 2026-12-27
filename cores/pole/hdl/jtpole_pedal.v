/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// One pedal (gas or brake) for the ADC0804. MAME's range is 0 to 0x90
// (polepos.cpp, PORT_MINMAX). The value is the larger of:
//   button  ramps by 0x10 per frame up to 0x90 while pressed (active low)
//           and back to 0 at the same rate, as MAME's PORT_KEYDELTA(16)
//   ana     analogue axis, 0-128 scaled to 0-0x90, with a small dead zone so
//           a resting stick reads 0 (the game calibrates the pedal at boot)

module jtpole_pedal(
    input             rst,
    input             clk,
    input             lvbl,
    input             button,   // active low
    input      [ 7:0] trigger,
    input      [ 7:0] ana,      // 0 (rest) to 128 (full)
    output reg [ 7:0] value
);

localparam [7:0] FULL = 8'h90, STEP = 8'h10, DEAD = 8'd8;

reg  [7:0] ramp, scaled;
reg        lvbl_l;
wire [8:0] ana9;

wire trigger_active = trigger >= (DEAD << 1);
wire [7:0] travel = trigger_active ? {1'b0, trigger[7:1]} + {7'd0, trigger[0]} : ana;
assign ana9 = { 1'b0, travel } + { 4'd0, travel[7:3] };   // x 1.125: 128 -> 0x90

always @* begin
    scaled = travel < DEAD ? 8'd0 : ana9 > { 1'b0, FULL } ? FULL : ana9[7:0];
    value  = scaled > ramp ? scaled : ramp;
end

always @(posedge clk) begin
    if( rst ) begin
        ramp   <= 0;
        lvbl_l <= 0;
    end else begin
        lvbl_l <= lvbl;
        if( !lvbl && lvbl_l ) begin
            if( !button && !trigger_active )
                ramp <= ramp >= FULL-STEP ? FULL : ramp + STEP;
            else
                ramp <= ramp <= STEP ? 8'd0 : ramp - STEP;
        end
    end
end

endmodule
