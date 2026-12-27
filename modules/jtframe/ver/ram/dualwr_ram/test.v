/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 11-12-2026 */

`timescale 1ns/1ps

module test;

localparam AW=4;

reg           clk=0;
reg  [  15:0] data0=0, data1=0;
reg  [AW-1:0] addr0=0, addr1=0;
reg  [   1:0] we0=0, we1=0;
wire [  15:0] q16;
wire [   7:0] q8;

reg  [  15:0] model[0:(2**AW)-1];
reg  [  15:0] expected;
integer       i, errors=0;

always #5 clk=~clk;

jtframe_dualwr_ram #(.AW(AW)) u_ram8(
    .clk0   ( clk        ),
    .data0  ( data0[7:0] ),
    .addr0  ( addr0      ),
    .we0    ( we0[0]     ),
    .clk1   ( clk        ),
    .data1  ( data1[7:0] ),
    .addr1  ( addr1      ),
    .we1    ( we1[0]     ),
    .q1     ( q8         )
);

jtframe_dualwr_ram16 #(.AW(AW)) u_ram16(
    .clk0   ( clk        ),
    .data0  ( data0      ),
    .addr0  ( addr0      ),
    .we0    ( we0        ),
    .clk1   ( clk        ),
    .data1  ( data1      ),
    .addr1  ( addr1      ),
    .we1    ( we1        ),
    .q1     ( q16        )
);

task cycle(input [1:0] w0, input [AW-1:0] a0, input [15:0] d0,
           input [1:0] w1, input [AW-1:0] a1, input [15:0] d1);
    begin
        we0   = w0; addr0 = a0; data0 = d0;
        we1   = w1; addr1 = a1; data1 = d1;
        if( a0==a1 ) we1 = we1 & ~we0;
        expected = model[a1];
        if( we1[0] ) expected[ 7:0] = d1[ 7:0];
        if( we1[1] ) expected[15:8] = d1[15:8];
        if( we1[0] ) model[a1][ 7:0] = d1[ 7:0];
        if( we1[1] ) model[a1][15:8] = d1[15:8];
        if( we0[0] ) model[a0][ 7:0] = d0[ 7:0];
        if( we0[1] ) model[a0][15:8] = d0[15:8];
        @(negedge clk);
        if( q16!==expected || q8!==expected[7:0] ) begin
            $display("got %h/%h, expected %h",q16,q8,expected);
            errors = errors+1;
        end
    end
endtask

initial begin
    for( i=0; i<2**AW; i=i+1 ) model[i]=0;
    @(negedge clk);
    cycle(2'b11,4'd2,16'h1234,2'b00,4'd2,16'h0000);
    cycle(2'b00,4'd0,16'h0000,2'b00,4'd2,16'h0000);
    cycle(2'b00,4'd0,16'h0000,2'b10,4'd2,16'habcd);
    cycle(2'b01,4'd2,16'h5678,2'b00,4'd9,16'h0000);
    cycle(2'b00,4'd0,16'h0000,2'b00,4'd2,16'h0000);
    for( i=0; i<4000; i=i+1 )
        cycle($random,$random,$random,$random,$random,$random);
    if( errors!=0 ) begin
        $display("FAIL");
        $fatal(1);
    end
    $display("PASS");
    $finish;
end

endmodule
