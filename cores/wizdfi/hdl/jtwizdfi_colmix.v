/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 10-12-2026 */

module jtwizdfi_colmix(
    input             rst, clk, pxl_cen,
    input             preLHBL, preLVBL, preHS, preVS,
    input      [ 7:0] pf1, pf2, pf3, pf4,
    input      [11:0] obj1, obj2,
    input             pf4_enabled, pf3_alpha,
    output     [10:0] pal_addr,
    input      [23:0] pal_data,
    output            LHBL, LVBL, HS, VS,
    output     [ 7:0] red, green, blue
);

wire obj1_valid = |obj1[3:0];
wire obj2_valid = |obj2[3:0];
wire [10:0] obj1_pen = {2'b10, obj1[8:0]};
wire [10:0] obj2_pen = {3'b110, obj2[7:0]};
wire [10:0] pf3_pen  = {3'b010, pf3};

reg [10:0] base, middle, top;
reg blend_middle, blend_top;

always @* begin
    base = pf4_enabled ? {3'b011, pf4} : 11'h200;
    if (obj1_valid && obj1[10:9] == 2'b11) base = obj1_pen;
    if (|pf2[3:0])                         base = {3'b001, pf2};
    if (obj1_valid && obj1[10:9] == 2'b10) base = obj1_pen;

    middle = pf3_pen;
    blend_middle = 0;
    if (|pf3[3:0]) begin
        if (pf3_alpha) blend_middle = 1;
        else           base = pf3_pen;
    end
    if (obj1_valid && !obj1[10]) begin
        base = obj1_pen;
        blend_middle = 0;
    end

    top = obj2_pen;
    blend_top = 0;
    if (obj2_valid) begin
        if (obj2[8]) blend_top = 1;
        else begin
            base = obj2_pen;
            blend_middle = 0;
        end
    end
    if (|pf1[3:0]) begin
        base = {3'b000, pf1};
        blend_middle = 0;
        blend_top = 0;
    end
end

reg [10:0] base_l, middle_l, top_l;
reg [ 2:0] phase;
reg        blend_middle_l, blend_top_l;
reg [23:0] rgb_base, rgb_mid, rgb;
wire [23:0] blend_under = blend_top_l && blend_middle_l ? rgb_mid : rgb_base;
wire [23:0] blend_over  = blend_top_l ? pal_data : rgb_mid;

assign pal_addr = phase == 0 ? base_l : phase == 1 ? middle_l : top_l;

function [23:0] average(input [23:0] a, input [23:0] b);
    reg [8:0] r, g, bl;
    begin
        r  = {1'b0,a[23:16]} + {1'b0,b[23:16]};
        g  = {1'b0,a[15:8]}  + {1'b0,b[15:8]};
        bl = {1'b0,a[7:0]}   + {1'b0,b[7:0]};
        average = {r[8:1],g[8:1],bl[8:1]};
    end
endfunction

always @(posedge clk) begin
    if (rst) begin
        phase <= 4;
        rgb <= 0;
    end else if (pxl_cen) begin
        phase <= 0;
        base_l <= base;
        middle_l <= middle;
        top_l <= top;
        blend_middle_l <= blend_middle;
        blend_top_l <= blend_top;
    end else if (phase < 4) begin
        phase <= phase + 1'd1;
        case (phase)
            1: rgb_base <= pal_data;
            2: rgb_mid  <= pal_data;
            3: rgb      <= (blend_middle_l || blend_top_l) ? average(blend_under, blend_over) : rgb_base;
            default:;
        endcase
    end
end

jtframe_blank #(
    .DLY ( 2  ),
    .DW  ( 24 )
) u_blank(
    .clk     ( clk                ),
    .pxl_cen ( pxl_cen            ),
    .preLHBL ( preLHBL            ),
    .preLVBL ( preLVBL            ),
    .LHBL    ( LHBL               ),
    .LVBL    ( LVBL               ),
    .preLBL  (                    ),
    .rgb_in  ( rgb                ),
    .rgb_out ( {red, green, blue} )
);

jtframe_sh #(
    .W ( 2 ),
    .L ( 2 )
) u_sync(
    .clk    ( clk            ),
    .clk_en ( pxl_cen        ),
    .din    ( {preHS, preVS} ),
    .drop   ( {HS, VS}       )
);

endmodule
