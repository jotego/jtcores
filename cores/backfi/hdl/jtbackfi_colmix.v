/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jtbackfi_colmix(
    input             clk, pxl_cen, LHBL, LVBL, right,
    input      [31:0] priority_mode,
    input      [ 7:0] tile1, tile2,
    input      [11:0] sprite,
    output reg [10:0] pal_addr,
    input      [15:0] pal_data,
    output     [ 7:0] red, green, blue
);

wire        above = priority_mode == 2;
wire        valid = priority_mode == 0 || above;
wire        tile1_opaque = |tile1[3:0];
wire        tile2_opaque = |tile2[3:0];
wire        show_sprite = (|sprite[3:0]) && !(above && tile2_opaque && sprite[9]);
wire [10:0] backdrop = {right,2'b01,8'd0};
wire [10:0] pen1 = {right,2'b00,tile1};
wire [10:0] pen2 = {right,2'b01,tile2};
wire [10:0] object_pen = {right,1'b1,sprite[8:0]};
wire [10:0] tile_pen = tile2_opaque && (above || !tile1_opaque) ? pen2 :
                       tile1_opaque ? pen1 : backdrop;

always @(posedge clk) if (pxl_cen)
    pal_addr <= !valid ? backdrop : show_sprite ? object_pen : tile_pen;

wire [7:0] r8 = {pal_data[ 4: 0],pal_data[ 4: 2]};
wire [7:0] g8 = {pal_data[ 9: 5],pal_data[ 9: 7]};
wire [7:0] b8 = {pal_data[14:10],pal_data[14:12]};

jtframe_blank #(
    .DLY ( 0  ),
    .DW  ( 24 )
) u_blank(
    .clk     ( clk              ),
    .pxl_cen ( pxl_cen          ),
    .preLHBL ( LHBL             ),
    .preLVBL ( LVBL             ),
    .LHBL    (                  ),
    .LVBL    (                  ),
    .preLBL  (                  ),
    .rgb_in  ( {r8,g8,b8}       ),
    .rgb_out ( {red,green,blue} )
);

endmodule
