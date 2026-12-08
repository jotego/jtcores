/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jtdietgo_colmix(
    input         clk,
    input         pxl_cen,
    input         preLHBL, preLVBL, preHS, preVS,
    input         pf2_enabled,
    input  [ 7:0] pf1, pf2, sprite,
    output [ 9:0] pal_addr,
    input  [31:0] pal_data,
    output        LHBL, LVBL, HS, VS,
    output [ 7:0] red, green, blue
);

assign pal_addr = |sprite[3:0] ? {2'd2, sprite} :
                  |pf1[3:0]    ? {2'd0, pf1}    :
                  pf2_enabled  ? {2'd1, pf2}    : 10'h100;

jtframe_blank #(
    .DLY ( 1  ),
    .DW  ( 24 )
) u_blank(
    .clk     ( clk                                              ),
    .pxl_cen ( pxl_cen                                          ),
    .preLHBL ( preLHBL                                          ),
    .preLVBL ( preLVBL                                          ),
    .LHBL    ( LHBL                                             ),
    .LVBL    ( LVBL                                             ),
    .preLBL  (                                                  ),
    .rgb_in  ( {pal_data[7:0], pal_data[15:8], pal_data[23:16]} ),
    .rgb_out ( {red, green, blue}                               )
);

jtframe_sh #(
    .W ( 2 ),
    .L ( 3 )
) u_sync(
    .clk    ( clk            ),
    .clk_en ( pxl_cen        ),
    .din    ( {preHS, preVS} ),
    .drop   ( {HS, VS}       )
);

endmodule
