/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 02-12-2026 */

module jttoobin_sync(
    input             rst,
    input             clk,
    input             pxl_cen,
    output reg [ 9:0] h,
    output reg [ 8:0] v,
    output            lhbl,
    output            lvbl,
    output reg        hs,
    output reg        vs,
    output            irq_sample,
    output            video_slot
);

assign lhbl       = !h[9];
assign lvbl       = !(v[8] && v[7]);
wire line_end = pxl_cen && h == 10'd639;
assign irq_sample = line_end;
assign video_slot = pxl_cen && h[2:0] == 3'd3;

always @(posedge clk) begin
    if (rst) begin
        h  <= 0;
        v  <= 0;
        hs <= 0;
        vs <= 0;
    end else if (pxl_cen) begin
        h <= line_end ? 10'd0 : h + 10'd1;
        if (line_end) v <= v == 9'd415 ? 9'd0 : v + 9'd1;
        if (h == 10'd543) hs <= 1;
        if (h == 10'd607) hs <= 0;
        if (line_end && v == 9'd415) vs <= 0;
        else if (h[5:0] == 6'd31) vs <= !lvbl && v[4:2] == 3'b001;
    end
end

endmodule
