/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 1-12-2026 */

module jtchkpop_colmix(
    input                clk, pxl_cen, pre_lhbl, pre_lvbl,
    input        [ 3:0]  gfx_en,
    input        [ 5:0]  char_pxl,
    input        [ 4:0]  obj_pxl,
    input        [ 3:0]  bmap_pxl,
    input        [10:0]  prom_addr,
    input        [ 3:0]  prom_data,
    input                prom_we,
    output               lhbl, lvbl,
    output       [ 7:0]  red, green, blue
);

wire [ 5:0] base = gfx_en[1] && obj_pxl[1:0]!=0 ? {1'b0,obj_pxl} :
                   gfx_en[0]                    ? char_pxl : 6'd0;
wire [ 9:0] pal_addr = {gfx_en[2] ? bmap_pxl : 4'd0,base};
wire [ 7:0] rgb;
wire [ 7:0] r = (rgb[0] ? 8'h21 : 8'd0)+(rgb[1] ? 8'h47 : 8'd0)+(rgb[2] ? 8'h97 : 8'd0);
wire [ 7:0] g = (rgb[3] ? 8'h21 : 8'd0)+(rgb[4] ? 8'h47 : 8'd0)+(rgb[5] ? 8'h97 : 8'd0);
wire [ 7:0] b = (rgb[6] ? 8'h52 : 8'd0)+(rgb[7] ? 8'had : 8'd0);

genvar i;
generate
    for( i=0; i<2; i=i+1 ) begin : gen_prom
        jtframe_prom #(
            .AW ( 10 ),
            .DW ( 4  )
        ) u_prom(
            .clk     ( clk                            ),
            .cen     ( 1'b1                           ),
            .data    ( prom_data                      ),
            .rd_addr ( pal_addr                       ),
            .wr_addr ( prom_addr[9:0]                 ),
            .we      ( prom_we && prom_addr[10]==i[0] ),
            .q       ( rgb[i*4+:4]                    )
        );
    end
endgenerate

jtframe_blank #(
    .DLY ( 2  ),
    .DW  ( 24 )
) u_blank(
    .clk     ( clk              ),
    .pxl_cen ( pxl_cen          ),
    .preLHBL ( pre_lhbl         ),
    .preLVBL ( pre_lvbl         ),
    .LHBL    ( lhbl             ),
    .LVBL    ( lvbl             ),
    .preLBL  (                  ),
    .rgb_in  ( {r,g,b}          ),
    .rgb_out ( {red,green,blue} )
);

endmodule
