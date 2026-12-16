/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_colmix(
    input            clk, pxl_cen, lh, lv, pal_bank,
    input      [3:0] gfx_en, bg, tx_color,
    input      [1:0] tx_pen,
    input      [7:0] obj_color,
    output     [7:0] rgb_addr,
    input      [3:0] r_data, g_data, b_data,
    output     [7:0] red, green, blue,
    output           LHBL, LVBL
);

function [7:0] dac(input [3:0] data);
    dac = (data[0] ? 8'h0e : 8'd0) + (data[1] ? 8'h1f : 8'd0) +
          (data[2] ? 8'h43 : 8'd0) + (data[3] ? 8'h8f : 8'd0);
endfunction

assign rgb_addr = gfx_en[3] && obj_color!=8'hff ? obj_color :
                  gfx_en[0] && |tx_pen ? {pal_bank,3'b111,tx_color} :
                  gfx_en[1] ? {pal_bank,3'b110,bg} : 8'd0;

jtframe_blank #(
    .DLY ( 1  ),
    .DW  ( 24 )
) u_blank(
    .clk     ( clk                                   ),
    .pxl_cen ( pxl_cen                               ),
    .preLHBL ( lh                                    ),
    .preLVBL ( lv                                    ),
    .LHBL    ( LHBL                                  ),
    .LVBL    ( LVBL                                  ),
    .preLBL  (                                       ),
    .rgb_in  ( {dac(r_data),dac(g_data),dac(b_data)} ),
    .rgb_out ( {red,green,blue}                      )
);

endmodule
