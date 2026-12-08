/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Colour mixer and RGB output stage (sheets 13A, 15B). See doc/video.md

module jtpole_colmix(
    input             clk,
    input             pxl_cen,
    input             v128,
    input             blank,    // COMPBLANK, aligned with the input pixels

    input      [ 7:0] alpha,    // {colour, pen}
    input      [ 7:0] view,
    input      [ 3:0] road,     // road colour PROM output
    input      [ 3:0] obj,      // MP4-1, 15 = transparent

    output     [ 7:0] apal_addr,
    input      [ 3:0] apal_data,
    output     [ 7:0] vpal_addr,
    input      [ 3:0] vpal_data,
    output reg [ 7:0] pal_addr,
    input      [ 3:0] rpal_data,
    input      [ 3:0] gpal_data,
    input      [ 3:0] bpal_data,

    output reg [ 7:0] red,
    output reg [ 7:0] green,
    output reg [ 7:0] blue,
    input      [ 3:0] gfx_en
);

// 2N3904 emitter level (SPICE) for codes 4-15, soft toe below. See doc/video.md
function [7:0] dac(input [3:0] c);
`ifdef SIMSCENE // MAME's linear weights, so scenes match MAME's snapshots
    dac = ({8{c[0]}} & 8'h0e) + ({8{c[1]}} & 8'h1f) +
          ({8{c[2]}} & 8'h43) + ({8{c[3]}} & 8'h8f);
`else
    case( c )
        4'd0 : dac = 8'd0;
        4'd1 : dac = 8'd4;
        4'd2 : dac = 8'd8;
        4'd3 : dac = 8'd14;
        4'd4 : dac = 8'd24;
        4'd5 : dac = 8'd41;
        4'd6 : dac = 8'd61;
        4'd7 : dac = 8'd80;
        4'd8 : dac = 8'd100;
        4'd9 : dac = 8'd120;
        4'd10: dac = 8'd142;
        4'd11: dac = 8'd162;
        4'd12: dac = 8'd188;
        4'd13: dac = 8'd209;
        4'd14: dac = 8'd233;
        default:dac = 8'd255;
    endcase
`endif
endfunction

reg  [3:0] pf, mux;
reg        aop, oop;

assign apal_addr = alpha;
assign vpal_addr = view;

always @* begin
    aop = apal_data != 4'hf && gfx_en[0];
    oop = obj       != 4'hf && gfx_en[3];
    pf  = v128 ? (road & {4{gfx_en[2]}}) : (vpal_data & {4{gfx_en[1]}});
    mux = aop ? apal_data : oop ? obj : pf;
end

always @(posedge clk) if(pxl_cen) begin
    pal_addr <= { blank, v128, aop, oop, mux };
    red      <= dac(rpal_data);
    green    <= dac(gpal_data);
    blue     <= dac(bpal_data);
end

endmodule
