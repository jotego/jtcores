/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

module jtargus_timer(
    input            rst,
    input            clk,
    input            pxl_cen,
    output           v_active,
    output reg [8:0] h, v,
    output reg [7:0] ly,
    output reg       h_window_n, h8_l,
    output           csync_n,
    output           copy_cen, line_cen, frame_cen
);

localparam [8:0] H_START = 9'd128, V_START = 9'd220;

wire h3_rise, h4_rise, nx_h8_l;

assign v_active  = v >= 9'd272 && v < 9'd496;
assign csync_n   = h_window_n && (v_active || v[8] || v[5:3] != 3'd4);
assign copy_cen  = !rst && pxl_cen && h[0];
assign line_cen  = !rst && pxl_cen && (&h);
assign frame_cen = line_cen && (&v);
assign h3_rise   = h[3:0] == 4'h7;
assign h4_rise   = h[4:0] == 5'h0f;
assign nx_h8_l   = h3_rise ? h[8] : h8_l;

always @(posedge clk) begin
    if (rst) begin
        h          <= H_START;
        v          <= V_START;
        ly         <= V_START[7:0];
        h8_l       <= 1'b0;
        h_window_n <= 1'b1;
    end else if (pxl_cen) begin
        h    <= line_cen ? H_START : h + 9'd1;
        h8_l <= nx_h8_l;
        if (line_cen) v <= frame_cen ? V_START : v + 9'd1;
        if (h4_rise) ly <= v[7:0];
        if (nx_h8_l) h_window_n <= 1'b1;
        else if (h4_rise) h_window_n <= !h[5] || h[6];
    end
end

endmodule
