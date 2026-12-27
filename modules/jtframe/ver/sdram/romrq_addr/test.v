`timescale 1ns/1ps

module test;
`include "test_tasks.vh"

localparam W=8; // SDRAM address width

reg          rst=1, clk=0, addr_ok=0;
reg  [W  :0] addr=0;
reg  [W-1:0] offset=0;
wire [W-1:0] b_full8, b_bank8, b_part8, b_full16, b_full32, l_full8, x_full8;
wire [  4:0] b_req;
integer      n;

// word address of a byte bus and its 32-bit aligned version
wire [W-1:0] word = addr[W:1], word32 = {addr[W:2],1'b0};

always #5 clk=~clk;

`define BCACHE(name,aw,dw,ain,idx) \
jtframe_romrq_bcache #(.SDRAMW(W),.AW(aw),.DW(dw)) name( \
    .rst(rst),.clk(clk),.clr(1'b0),.offset(offset), \
    .din(16'd0),.din_ok(1'b0),.dst(1'b0),.we(1'b0),.req(b_req[idx]),.sdram_addr(b_``name), \
    .addr(ain),.addr_ok(addr_ok),.data_ok(),.dout());

// byte buses spanning the whole bank have one more address bit than the SDRAM
`BCACHE(full8, W+1, 8,addr,         0)
`BCACHE(bank8, W,   8,addr[W-1:0],  1)
`BCACHE(part8, W-2, 8,addr[W-3:0],  2)
`BCACHE(full16,W,  16,addr[W-1:0],  3)
`BCACHE(full32,W,  32,addr[W-1:0],  4)

jtframe_romrq_lcache #(.SDRAMW(W),.AW(W+1),.DW(8),.CACHE_SIZE(16),.BURSTLEN(32)) full8_lcache(
    .rst(rst),.clk(clk),.clr(1'b0),.offset(offset),
    .din(16'd0),.din_ok(1'b0),.dst(1'b0),.we(1'b0),.req(),.sdram_addr(l_full8),
    .addr(addr),.addr_ok(addr_ok),.data_ok(),.dout());

jtframe_romrq_xscache #(.SDRAMW(W),.AW(W+1),.DW(8)) full8_xscache(
    .rst(rst),.clk(clk),.clr(1'b0),.offset(offset),
    .din(16'd0),.dst(1'b0),.we(1'b0),.req(),.sdram_addr(x_full8),
    .addr(addr),.addr_ok(addr_ok),.data_ok(),.dout());

// each address is requested right after reset, so it is always a miss
task check(input [W:0] a, input [W-1:0] ofs);
    reg [W-1:0] sum;
    begin
        @(negedge clk); rst=1; addr=a; offset=ofs; addr_ok=1;
        @(negedge clk); rst=0; #1;
        assert_msg(&b_req, "a miss must request SDRAM data");
        sum = ofs+word32;
        assert_msg(b_full8 ===sum, "bcache: wrong address for a whole-bank byte bus");
        sum = ofs+{1'b0,word32[W-2:0]};
        assert_msg(b_bank8 ===sum, "bcache: wrong address for a half-bank byte bus");
        sum = ofs+{3'd0,word32[W-4:0]};
        assert_msg(b_part8 ===sum, "bcache: wrong address for a byte bus");
        sum = ofs+{a[W-1:1],1'b0};
        assert_msg(b_full16===sum, "bcache: wrong address for a 16-bit bus");
        assert_msg(b_full32===sum, "bcache: wrong address for a 32-bit bus");
        sum = ofs+word;
        assert_msg(l_full8 ==={sum[W-1:1],1'b0}, "lcache: wrong address for a whole-bank byte bus");
        assert_msg(x_full8 ===sum, "xscache: wrong address for a whole-bank byte bus");
    end
endtask

initial begin
    for(n=0; n<(2<<W); n=n+1) check(n[W:0], 0);
    // offsets with and without carry into the upper bits, and wrapping around
    for(n=0; n<(2<<W); n=n+7) begin
        check(n[W:0], 8'h40);
        check(n[W:0], 8'h7e);
        check(n[W:0], 8'hc3);
    end
    pass();
end
endmodule
