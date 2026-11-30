/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-11-2026 */

module jttmblpp_colmix(
    input             clk,
    input             pxl_cen,
    input             tumble,
    input             LHBL_in, LVBL_in,
    input             pf2_enabled,
    input      [ 7:0] pf1, pf2, sprite,
    output reg [ 9:0] pal_addr,
    input      [15:0] pal_data,
    output            LHBL, LVBL,
    output     [ 7:0] red, green, blue
);

wire fg = |pf1[3:0];
wire bg = pf2_enabled && (tumble || |pf2[3:0]);
wire obj = |sprite[3:0];

always @* begin
    if (obj && (tumble || !fg))
        pal_addr = {2'b00, sprite};
    else if (fg)
        pal_addr = {2'b01, pf1};
    else if (bg)
        pal_addr = {2'b10, pf2};
    else
        pal_addr = 10'h300;
end

wire [7:0] r8 = {2{pal_data[ 3:0]}};
wire [7:0] g8 = {2{pal_data[ 7:4]}};
wire [7:0] b8 = {2{pal_data[11:8]}};

jtframe_blank #(
    .DLY ( 1  ),
    .DW  ( 24 )
) u_blank(
    .clk     ( clk                ),
    .pxl_cen ( pxl_cen            ),
    .preLHBL ( LHBL_in            ),
    .preLVBL ( LVBL_in            ),
    .LHBL    ( LHBL               ),
    .LVBL    ( LVBL               ),
    .preLBL  (                    ),
    .rgb_in  ( {r8, g8, b8}       ),
    .rgb_out ( {red, green, blue} )
);

endmodule
