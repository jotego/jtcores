/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jthrdhd_video(
    input             rst, clk, pxl_cen, flip,
    output            LHBL, LVBL, HS,
    output reg        VS,
    output     [ 3:0] red, green, blue,
    output     [12:0] sprite_addr,
    input      [ 7:0] sprite_data,
    output     [ 8:0] palette_addr,
    input      [ 7:0] palette_data,
    output     [16:1] gfx_addr,
    output            gfx_cs,
    input             gfx_lo_ok, gfx_hi_ok,
    input      [15:0] gfx_lo_data, gfx_hi_data
);

localparam [8:0] HS_START = 9'd306,
                 HS_END   = 9'd334;

reg [8:0] h, v;
wire new_line = pxl_cen && h == 9'd383;
wire [8:0] render_line = v >= 9'd262 ? v - 9'd262 : v + 9'd2;
wire draw_bank, draw_we;
wire [7:0] draw_addr, draw_data, pixel;
wire [11:0] rgb;

assign LHBL = h < 9'd256;
assign LVBL = v >= 9'd16 && v < 9'd240;
assign HS   = h >= HS_START && h < HS_END;
assign {red, green, blue} = LHBL && LVBL ? rgb : 12'd0;

always @(posedge clk) begin
    if (rst) begin
        h  <= 9'd383;
        v  <= 9'd263;
        VS <= 0;
    end else if (pxl_cen) begin
        h <= new_line ? 9'd0 : h + 9'd1;
        if (new_line) v <= v == 9'd263 ? 9'd0 : v + 9'd1;
        if (h == HS_END - 9'd1) VS <= v >= 9'd248 && v < 9'd252;
    end
end

jthrdhd_obj u_obj(
    .rst         ( rst         ),
    .clk         ( clk         ),
    .start       ( new_line    ),
    .flip        ( flip        ),
    .render_line ( render_line ),
    .draw_bank   ( draw_bank   ),
    .vram_addr   ( sprite_addr ),
    .vram_data   ( sprite_data ),
    .gfx_addr    ( gfx_addr    ),
    .gfx_cs      ( gfx_cs      ),
    .gfx_lo_ok   ( gfx_lo_ok   ),
    .gfx_hi_ok   ( gfx_hi_ok   ),
    .gfx_lo_data ( gfx_lo_data ),
    .gfx_hi_data ( gfx_hi_data ),
    .line_addr   ( draw_addr   ),
    .line_data   ( draw_data   ),
    .line_we     ( draw_we     )
);

jtframe_dual_ram #(
    .AW ( 9 )
) u_line(
    .clk0  ( clk                          ),
    .addr0 ( {draw_bank, draw_addr}       ),
    .data0 ( draw_data                    ),
    .we0   ( draw_we && draw_bank != v[0] ),
    .q0    (                              ),
    .clk1  ( clk                          ),
    .addr1 ( {v[0], h[7:0]}               ),
    .data1 ( 8'd0                         ),
    .we1   ( 1'b0                         ),
    .q1    ( pixel                        )
);

jthrdhd_colmix u_colmix(
    .rst          ( rst          ),
    .clk          ( clk          ),
    .pxl_cen      ( pxl_cen      ),
    .pixel        ( pixel        ),
    .palette_addr ( palette_addr ),
    .palette_data ( palette_data ),
    .rgb          ( rgb          )
);

endmodule
