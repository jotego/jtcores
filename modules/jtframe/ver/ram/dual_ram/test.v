// SPDX-License-Identifier: GPL-3.0-or-later
`timescale 1ns/1ps
module test;
reg clk=0;
always #5 clk=~clk;

reg [6:0] addr0=0, addr1=1;
reg [1:0] we0=0, we1=0;
reg [15:0] data0=0, data1=0;
reg cen0=1, cen1=1;
wire [15:0] q0, q1;
wire [7:0] low0, low1;
reg [15:0] model[0:127];

jtframe_dual_ram16 #(.AW(7)) dut(
    .clk0(clk), .we0(cen0 ? we0 : 2'b0),
    .clk1(clk), .we1(cen1 ? we1 : 2'b0), .*
);

// Replay the low byte with clock enables. A disabled port must ignore
// both a changed address and any write request.
jtframe_dual_ram_cen #(.AW(7)) gated(
    .clk0(clk), .cen0(cen0), .addr0(cen0 ? addr0 : ~addr0),
    .data0(data0[7:0]), .we0(we0[0]), .q0(low0),
    .clk1(clk), .cen1(cen1), .addr1(cen1 ? addr1 : ~addr1),
    .data1(data1[7:0]), .we1(we1[0]), .q1(low1)
);

initial begin
    for (integer i=0; i<128; i++) model[i]=0;
    @(negedge clk);
    repeat (4096) begin
        cen0=$random; cen1=$random;
        if (cen0) addr0=$random;
        if (cen1) addr1=$random;
        // Avoid undefined collisions without changing a held address.
        if (addr0==addr1) begin
            if (cen0) addr0=addr0+1'b1;
            else      addr1=addr1+1'b1;
        end
        data0=$random; data1=$random;
        we0=$random; we1=$random;
        if (cen0 && we0[0]) model[addr0][7:0]=data0[7:0];
        if (cen0 && we0[1]) model[addr0][15:8]=data0[15:8];
        if (cen1 && we1[0]) model[addr1][7:0]=data1[7:0];
        if (cen1 && we1[1]) model[addr1][15:8]=data1[15:8];
        @(negedge clk);
        if (q0!==model[addr0] || q1!==model[addr1]) $fatal(1,"Dual-port byte write");
        if (low0!==q0[7:0] || low1!==q1[7:0]) $fatal(1,"Clock enable or held address");
    end
    $display("PASS");
    $finish;
end
endmodule
