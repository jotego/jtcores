/* SPDX-FileCopyrightText: 2027 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 02-01-2027 */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1, pxl_cen = 0, alpha = 0;
reg  [ 7:0] pf1 = 0, pf2 = 1, pf3 = 0;
reg  [11:0] obj1 = 0, obj2 = 0;
reg  [23:0] pal_data;
wire [10:0] pal_addr;
wire [23:0] rgb;

always #5 clk = ~clk;
always @(posedge clk) begin
    case (pal_addr)
        11'h001: pal_data <= 24'hf0f0f0;
        11'h101: pal_data <= 24'h00d000;
        11'h201: pal_data <= 24'h0000e0;
        11'h301: pal_data <= 24'h202020;
        11'h401: pal_data <= 24'hf00000;
        11'h501: pal_data <= 24'hf08000;
        11'h601: pal_data <= 24'h00e0e0;
        default: pal_data <= 24'hxxxxxx;
    endcase
end

jtwizdfi_colmix dut(
    .rst         ( rst        ),
    .clk         ( clk        ),
    .pxl_cen     ( pxl_cen    ),
    .preLHBL     ( 1'b1       ),
    .preLVBL     ( 1'b1       ),
    .preHS       ( 1'b0       ),
    .preVS       ( 1'b0       ),
    .pf1         ( pf1        ),
    .pf2         ( pf2        ),
    .pf3         ( pf3        ),
    .pf4         ( 8'h01      ),
    .obj1        ( obj1       ),
    .obj2        ( obj2       ),
    .pf4_enabled ( 1'b1       ),
    .pf3_alpha   ( alpha      ),
    .pal_addr    ( pal_addr   ),
    .pal_data    ( pal_data   ),
    .LHBL        (            ),
    .LVBL        (            ),
    .HS          (            ),
    .VS          (            ),
    .red         ( rgb[23:16] ),
    .green       ( rgb[15:8]  ),
    .blue        ( rgb[7:0]   )
);

`include "test_tasks.vh"

task pixel;
    begin
        pxl_cen = 1;
        @(negedge clk);
        pxl_cen = 0;
        repeat(7) @(negedge clk);
    end
endtask

task check(input [23:0] expected);
    begin
        pixel();
        pixel();
        assert_msg(rgb===expected, $sformatf("obj1=%h obj2=%h pf3=%h alpha=%b expected=%h got=%h",
                   obj1, obj2, pf3, alpha, expected, rgb));
    end
endtask

initial begin
    repeat(3) @(negedge clk);
    rst = 0;
    pf3 = 1;
    alpha = 1;
    obj2 = 12'h101;
    check(24'h0070e0);
    obj1 = 12'h401;
    check(24'h0070e0);
    obj2 = 12'h100;
    check(24'h780070);
    obj1 = 12'h601;
    check(24'h006870);
    obj1 = 12'h001;
    obj2 = 12'h101;
    check(24'h787070);
    obj1 = 12'h301;
    check(24'h78b070);
    obj1 = 0;
    pf3 = 8'h10;
    check(24'h00d870);
    pf2 = 0;
    check(24'h108080);
    pf3 = 1;
    alpha = 0;
    check(24'h0070e0);
    alpha = 1;
    obj2 = 12'h001;
    check(24'h00e0e0);
    pf1 = 1;
    obj2 = 12'h101;
    check(24'hf0f0f0);
    pass();
end

endmodule
