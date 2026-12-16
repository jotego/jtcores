/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_timing(
    input            clk, pxl_cen,
    output     [8:0] h, v, vrender,
    output           hinit, LHBL, LVBL, HS, VS,
    output           vblank, io_run
);

wire line_start = pxl_cen && h==0;
assign vblank = line_start && v==224;
assign io_run = line_start && v==0;

jtframe_vtimer #(
    .HB_START ( 9'd287 ),
    .HB_END   ( 9'd383 ),
    .HS_START ( 9'd321 ),
    .HS_END   ( 9'd349 ),
    .VB_START ( 9'd223 ),
    .VB_END   ( 9'd263 ),
    .VS_START ( 9'd241 ),
    .VS_END   ( 9'd244 )
) u_timer(
    .clk      ( clk     ),
    .pxl_cen  ( pxl_cen ),
    .vdump    ( v       ),
    .vrender  ( vrender ),
    .vrender1 (         ),
    .H        ( h       ),
    .Hinit    ( hinit   ),
    .Vinit    (         ),
    .LHBL     ( LHBL    ),
    .LVBL     ( LVBL    ),
    .HS       ( HS      ),
    .VS       ( VS      )
);

endmodule
