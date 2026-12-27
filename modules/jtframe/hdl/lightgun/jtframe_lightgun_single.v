/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jtframe_lightgun_single #(parameter BUTTONS=2)(
    input            rst,
    input            clk,
    input            en,

    input      [9:0] raw1_in,
    input      [9:0] raw2_in,
    input      [9:0] joy1_in,
    input      [9:0] joy2_in,
    input      [3:0] start_in,
    input      [8:0] gun1_x_in, gun1_y_in,
    input      [8:0] gun2_x_in, gun2_y_in,
    input      [8:0] cross1_x_in, cross1_y_in,
    input      [8:0] cross2_x_in, cross2_y_in,
    input      [1:0] cross_disable_in,

    output     [9:0] joy1,
    output     [3:0] start,
    output     [8:0] gun1_x, gun1_y,
    output     [8:0] cross1_x, cross1_y,
    output     [1:0] cross_disable
);

localparam       BTOP = BUTTONS > 6 ? 9 : BUTTONS+3;
localparam [10:0] MASK = ((11'd1 << (BTOP+1)) - 11'd1) & ~11'hf;

reg  [BTOP-3:0] p1_l, p2_l;
reg             sel2;
wire [BTOP-3:0] p1_now, p2_now;
wire            p1_new, p2_new;

assign p1_now = ~{ raw1_in[BTOP:4], start_in[0] };
assign p2_now = ~{ raw2_in[BTOP:4], start_in[1] };
assign p1_new = |(p1_now & ~p1_l);
assign p2_new = |(p2_now & ~p2_l);

always @(posedge clk) begin
    if( rst || !en ) begin
        sel2 <= 0;
        p1_l <= 0;
        p2_l <= 0;
    end else begin
        p1_l <= p1_now;
        p2_l <= p2_now;
        if( p2_new && !p1_new ) sel2 <= 1;
        if( p1_new && !p2_new ) sel2 <= 0;
    end
end

assign joy1     = en ? joy1_in & (joy2_in | ~MASK[9:0]) : joy1_in;
assign start    = en ? { start_in[3:1], start_in[0] & start_in[1] } : start_in;
assign gun1_x   = sel2 ? gun2_x_in   : gun1_x_in;
assign gun1_y   = sel2 ? gun2_y_in   : gun1_y_in;
assign cross1_x = sel2 ? cross2_x_in : cross1_x_in;
assign cross1_y = sel2 ? cross2_y_in : cross1_y_in;
assign cross_disable = !en ? cross_disable_in :
                       { 1'b1, sel2 ? cross_disable_in[1] : cross_disable_in[0] };

endmodule
