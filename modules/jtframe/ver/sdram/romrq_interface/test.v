`timescale 1ns/1ps

module test;
`include "test_tasks.vh"

// path 0: bcache, 1: lcache at offset 0; paths 2, 3: the same at offset 4 words
localparam [21:0] OFS0=22'd0, OFS1=22'd4;

reg rst=1'b1, clk=0;
reg [11:0] addr=0;
reg addr_ok=0;
wire [3:0] init, ok, req;
wire [7:0] dout[0:3];
integer n;

always #5 clk=~clk;

cache_path #(.LARGE(0),.OFS(OFS0)) uut_bcache(
    .rst(rst), .clk(clk), .addr(addr), .addr_ok(addr_ok),
    .init(init[0]), .dout(dout[0]), .data_ok(ok[0]), .req(req[0]));
cache_path #(.LARGE(1),.OFS(OFS0)) uut_lcache(
    .rst(rst), .clk(clk), .addr(addr), .addr_ok(addr_ok),
    .init(init[1]), .dout(dout[1]), .data_ok(ok[1]), .req(req[1]));
cache_path #(.LARGE(0),.OFS(OFS1)) uut_bcache_ofs(
    .rst(rst), .clk(clk), .addr(addr), .addr_ok(addr_ok),
    .init(init[2]), .dout(dout[2]), .data_ok(ok[2]), .req(req[2]));
cache_path #(.LARGE(1),.OFS(OFS1)) uut_lcache_ofs(
    .rst(rst), .clk(clk), .addr(addr), .addr_ok(addr_ok),
    .init(init[3]), .dout(dout[3]), .data_ok(ok[3]), .req(req[3]));

// SDRAM word w holds {w[7:0],~w[7:0]}: the byte at a comes from word a/2+offset
function [7:0] expected(input [11:0] a, input [21:0] ofs);
    reg [21:0] w;
    begin
        w = {11'd0,a[11:1]}+ofs;
        expected = a[0] ? w[7:0] : ~w[7:0];
    end
endfunction

task request(input [11:0] a, input expect_b_hit, input expect_l_hit);
    integer timeout, k;
    integer latency[0:3];
    reg [3:0] seen_req, seen_ok, expect_hit;
    reg [7:0] response;
    begin
        seen_req=0; seen_ok=0;
        expect_hit={expect_l_hit,expect_b_hit,expect_l_hit,expect_b_hit};
        @(negedge clk); addr=a; addr_ok=1;
        for(timeout=0; timeout<200; timeout=timeout+1) begin
            @(posedge clk); #1;
            seen_req = seen_req | req;
            for(k=0; k<4; k=k+1) if(ok[k] && !seen_ok[k]) begin
                seen_ok[k]=1; latency[k]=timeout;
                response = dout[k];
                assert_msg(^response !== 1'bx, "dout is unknown when data_ok is high");
                if(response !== expected(a, k<2 ? OFS0 : OFS1)) begin
                    $display("path %0d: wrong data at %03h, got %02h expected %02h",
                        k, a, response, expected(a, k<2 ? OFS0 : OFS1));
                    fail();
                end
            end
            if(&seen_ok) begin
                for(k=0; k<4; k=k+1) if(expect_hit[k] == seen_req[k]) begin
                    $display("path %0d: %s at %03h, expected a %s", k, seen_req[k] ? "miss" : "hit",
                        a, expect_hit[k] ? "hit" : "miss");
                    fail();
                end
                $display("addr=%03h bcache=%0d/%0d cycles lcache=%0d/%0d cycles",a,
                    latency[0],latency[2],latency[1],latency[3]);
                @(negedge clk); addr_ok=0;
                repeat(8) @(posedge clk);
                disable request;
            end
        end
        $display("Timed out waiting for ROM response"); fail();
    end
endtask

initial begin
    repeat(4) @(posedge clk); rst=0;
    wait(init==0);
    repeat(2) @(posedge clk);
    // First accesses miss. A 64-bit burst fills both bcache entries, so the
    // second half of the 4-word block hits too (DOUBLE=1)
    request(12'h020,0,0); request(12'h021,1,1); request(12'h022,1,1);
    request(12'h024,1,1); request(12'h027,1,1);     // second entry, burst started in the lower half
    request(12'h07c,0,0); request(12'h07a,1,1);     // the burst wraps inside the 4-word block:
    request(12'h078,1,1);                           // second entry is 078, below the request
    request(12'h080,0,0); request(12'h123,0,0); request(12'h001,0,0);
    request(12'h124,0,1); request(12'h120,1,1);     // bcache keeps only the last burst
    pass();
end
endmodule

// One complete SDRAM path per cache prevents arbitration from changing either
// observed consumer latency.  The models have identical deterministic data.
module cache_path #(parameter LARGE=0, parameter [21:0] OFS=0)(
    input rst, clk, input [11:0] addr, input addr_ok,
    output init, output [7:0] dout, output data_ok, output req);
wire ack, dst, rdy;
reg selected;
wire [21:0] rq_addr;
wire [15:0] data_read;
wire [21:0] ba0_addr=rq_addr;
wire [3:0] rd={3'b000,req};
wire [3:0] wr=0;
wire [3:0] acks, dsts, rdys;
wire [15:0] dq;
wire [12:0] sdram_a;
wire [1:0] sdram_dqm, sdram_ba;
wire sdram_nwe,sdram_ncas,sdram_nras,sdram_ncs,sdram_cke;
reg clk_sdram=0;
integer i;

// SDRAM clock 3 ns late with SHIFTED=1: data is sampled from the right cycle
always @(clk) #3 clk_sdram=clk;

jtframe_romrq #(.SDRAMW(22),.AW(12),.DW(8),.CACHE_SIZE(LARGE?1024:0),
    .CACHE_LARGE(LARGE),.BURSTLEN(64),.DOUBLE(1)) uut(
    .rst(rst|init),.clk(clk),.clr(1'b0),.offset(OFS),
    .din(data_read),.din_ok(rdy),.dst(dst),.we(selected),.req(req),
    .sdram_addr(rq_addr),.addr(addr),.addr_ok(addr_ok),.data_ok(data_ok),.dout(dout));

jtframe_sdram64 #(.AW(22),.HF(1),.SHIFTED(1),.BA0_LEN(64),.BA1_LEN(16),.BA2_LEN(16),.BA3_LEN(16)) u_ctrl(
    .rst(rst),.clk(clk),.clk_dq(clk),.init(init),.ba0_addr(ba0_addr),.ba1_addr(22'd0),.ba2_addr(22'd0),.ba3_addr(22'd0),
    .rd(rd),.wr(wr),.ba0_din(16'd0),.ba0_dsn(2'b11),.ba1_din(16'd0),.ba1_dsn(2'b11),.ba2_din(16'd0),.ba2_dsn(2'b11),.ba3_din(16'd0),.ba3_dsn(2'b11),
    .prog_en(1'b0),.prog_addr(22'd0),.prog_rd(1'b0),.prog_wr(1'b0),.prog_din(16'd0),.prog_dsn(2'd0),.prog_ba(2'd0),.rfsh(1'b0),
    .ack(acks),.dst(dsts),.dok(),.rdy(rdys),.dout(data_read),
    .sdram_dq(dq),.sdram_a(sdram_a),.sdram_dqml(sdram_dqm[0]),.sdram_dqmh(sdram_dqm[1]),.sdram_ba(sdram_ba),
    .sdram_nwe(sdram_nwe),.sdram_ncas(sdram_ncas),.sdram_nras(sdram_nras),.sdram_ncs(sdram_ncs),.sdram_cke(sdram_cke));
assign ack=acks[0]; assign dst=dsts[0]; assign rdy=rdys[0];
always @(posedge clk) begin
    if(rst|init) selected <= 0;
    else if(ack) selected <= 1;
    else if(rdy) selected <= 0;
end

mt48lc16m16a2 u_sdram(.Clk(clk_sdram),.Cke(sdram_cke),.Dq(dq),.Addr(sdram_a),.Ba(sdram_ba),
    .Cs_n(sdram_ncs),.Ras_n(sdram_nras),.Cas_n(sdram_ncas),.We_n(sdram_nwe),.Dqm(sdram_dqm),
    .downloading(1'b0),.VS(1'b0),.frame_cnt(0));
initial for(i=0;i<4096;i=i+1) u_sdram.Bank0[i] = {i[7:0],~i[7:0]};
endmodule
