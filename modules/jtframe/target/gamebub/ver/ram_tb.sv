// SPDX-License-Identifier: GPL-3.0-or-later
// Check byte writes and write-first reads against the vendor block model.
// Simultaneous accesses to the same address are deliberately excluded.
`timescale 1ns/1ps
module ram_tb;
reg clk=0;
always #5 clk=~clk;
reg [6:0] addr0=0,addr1=1;
reg [1:0] we0=0,we1=0;
reg [15:0] data0=0,data1=0;
wire [15:0] q0,q1;
reg [15:0] m[0:127];
jtframe_dual_ram16 #(.AW(7)) dut(.clk0(clk),.clk1(clk),.*);
initial begin
 for(integer i=0;i<128;i++) m[i]=0;
 repeat(30) @(negedge clk);
 for(integer i=0;i<4096;i++) begin
  addr0=$random; addr1=$random;
  if(addr1==addr0) addr1=addr0+1'b1;
  data0=$random;data1=$random;we0=$random;we1=$random;
  if(we0[0]) m[addr0][7:0]=data0[7:0];
  if(we0[1]) m[addr0][15:8]=data0[15:8];
  if(we1[0]) m[addr1][7:0]=data1[7:0];
  if(we1[1]) m[addr1][15:8]=data1[15:8];
  @(negedge clk);
  if(q0!==m[addr0] || q1!==m[addr1]) $fatal(1,"cycle %0d got %h,%h expected %h,%h",i,q0,q1,m[addr0],m[addr1]);
 end
 $display("PASS RAMB18E1 port A and B, 4096 cycles");
 $finish;
end
endmodule
