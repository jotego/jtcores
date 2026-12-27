/* SPDX-FileCopyrightText: 2026 Chris Watson
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-11-2026 */

module jtbombjack_colmix(
    input             rst,
    input             clk,
    input             pxl_cen,
    input             LHBL,
    input             LVBL,

    input      [ 7:0] obj_pxl,
    input      [ 6:0] char_pxl,
    input      [ 6:0] bg_pxl,

    output reg [ 7:1] prd_addr,
    input      [15:0] prd_data,

    output     [ 3:0] red,
    output     [ 3:0] green,
    output     [ 3:0] blue,
    input      [ 3:0] gfx_en
);

wire [6:0] oc, sc, bc;
reg [11:0] rgb;

assign oc       = gfx_en[3] ? { obj_pxl[7:4], obj_pxl[2:0] } : 7'd0;
assign sc       = gfx_en[0] ? char_pxl : 7'd0;
assign bc       = gfx_en[1] ? bg_pxl   : 7'd0;
assign { blue, green, red } = LHBL & LVBL ? rgb : 12'd0;

always @(posedge clk) begin
    if( rst ) begin
        prd_addr <= 0;
        rgb      <= 0;
    end else if( pxl_cen ) begin
        prd_addr <= oc[2:0]!=0 ? oc : sc[2:0]!=0 ? sc : bc[2:0]!=0 ? bc : 7'd0;
        rgb      <= prd_data[11:0];
    end
end

endmodule
