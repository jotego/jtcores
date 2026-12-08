/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jthrdhd_video(
    input             rst, clk, pxl_cen, flip,
    output            LHBL, LVBL, HS, VS,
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

localparam [8:0] H_LAST = 9'd383;

wire [8:0] h, v, render_line;
wire line_start;
wire new_line = pxl_cen && line_start;
wire draw_bank, draw_we;
wire [7:0] draw_addr, draw_data, pixel;
wire [11:0] rgb;

assign {red, green, blue} = LHBL && LVBL ? rgb : 12'd0;

jtframe_vtimer #(
    .HCNT_END ( H_LAST        ),
    .HB_START ( 9'd255        ),
    .HB_END   ( H_LAST        ),
    .HS_START ( 9'd305        ),
    .HS_END   ( 9'd333        ),
    .H_VB     ( H_LAST        ),
    .H_VNEXT  ( H_LAST        ),
    .HINIT    ( H_LAST - 9'd1 ),
    .VB_START ( 9'd239        ),
    .VB_END   ( 9'd15         ),
    .VS_START ( 9'd248        ),
    .VS_END   ( 9'd252        ),
    .VCNT_END ( 9'd263        )
) u_timing(
    .clk      ( clk         ),
    .pxl_cen  ( pxl_cen     ),
    .vdump    ( v           ),
    .vrender  (             ),
    .vrender1 ( render_line ),
    .H        ( h           ),
    .Hinit    ( line_start  ),
    .Vinit    (             ),
    .LHBL     ( LHBL        ),
    .LVBL     ( LVBL        ),
    .HS       ( HS          ),
    .VS       ( VS          )
);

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
