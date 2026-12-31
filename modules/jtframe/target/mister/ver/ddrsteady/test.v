`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

reg clk=0, rst=1, steady=1, compare=1;
always #5 clk = ~clk;

wire [ 1:0] bad, g_busy, g_ready, g_rd, g_we, fb_done, line, fb_clr;
wire [15:0] reads0, reads1, lines0, lines1;
wire [15:0] reads[0:1], lines[0:1];
reg  [15:0] prev;
integer     k, differ=0, ldiffer=0, ddr_differ=0;
wire [ 1:0] ready;

genvar i;
generate for( i=0; i<2; i=i+1 ) begin: copy
    wire [ 7:0] gb, gbe, db, dbe, lb, lbe;
    wire [28:0] ga, da, la;
    wire [63:0] gd, gq, dd, dq, ld, lq;
    wire        dr, dw, dbusy, lr, lw, lbusy, lready;

    requester u_req(
        .rst(rst), .clk(clk), .burstcnt(gb), .addr(ga), .rd(g_rd[i]), .we(g_we[i]), .be(gbe), .din(gd),
        .busy(g_busy[i]), .dout(gq), .ready(g_ready[i]), .bad(bad[i]), .reads(reads[i])
    );

    jtframe_mister_ddrsteady #(.LATENCY(192)) uut(
        .clk(clk), .steady(steady), .game_burstcnt(gb), .game_addr(ga), .game_rd(g_rd[i]), .game_we(g_we[i]), .game_be(gbe),
        .game_din(gd), .game_busy(g_busy[i]), .game_dout(gq), .game_dout_ready(g_ready[i]),
        .ddr_burstcnt(db), .ddr_addr(da), .ddr_rd(dr), .ddr_we(dw), .ddr_be(dbe), .ddr_din(dd),
        .ddr_busy(dbusy), .ddr_dout(dq), .ddr_dout_ready(ready[i])
    );

    ddr_model #(.SEED(1+i*1000)) u_ddr(
        .clk(clk), .burstcnt(db), .addr(da), .rd(dr), .we(dw), .be(dbe), .din(dd),
        .busy(dbusy), .dout(dq), .ready(ready[i])
    );

    line_req u_line(
        .rst(rst), .clk(clk), .steady(steady), .burstcnt(lb), .addr(la), .rd(lr), .we(lw), .be(lbe), .din(ld),
        .busy(lbusy), .dout(lq), .ready(lready), .fb_done(fb_done[i]), .line(line[i]), .fb_clr(fb_clr[i]), .lines(lines[i])
    );

    ddr_model #(.SEED(5+i*1000)) u_lddr(
        .clk(clk), .burstcnt(lb), .addr(la), .rd(lr), .we(lw), .be(lbe), .din(ld),
        .busy(lbusy), .dout(lq), .ready(lready)
    );
end endgenerate

always @(posedge clk) if( !rst && compare ) begin
    if( ready[0]!=ready[1] ) ddr_differ = ddr_differ+1;
    if( g_ready[0]!=g_ready[1] || g_busy[0]!=g_busy[1] ) differ = differ+1;
    if( fb_done[0]!=fb_done[1] || line[0]!=line[1] || fb_clr[0]!=fb_clr[1] ) ldiffer = ldiffer+1;
end

initial begin
    repeat(20) @(posedge clk);
    rst = 0;
    repeat(400_000) @(posedge clk);
    $display("%0d reads, %0d lines. DDR differs in %0d cycles, the game in %0d, the lines in %0d",
        reads[0], lines[0], ddr_differ, differ, ldiffer );
    assert_msg( bad==0, "wrong data" );
    assert_msg( reads[0]>1000, "too few reads" );
    assert_msg( lines[0]>100, "too few lines" );
    assert_msg( ddr_differ>1000, "both DDR models behave the same" );
    assert_msg( differ==0, "the game sees the DDR delays" );
    assert_msg( ldiffer==0, "the line buffer shows the DDR delays" );
    compare = 0;
    for( k=0; k<20; k=k+1 ) begin
        prev   = reads[0];
        steady = k[0];
        repeat(5_000+k) @(posedge clk);
        assert_msg( reads[0]>prev+16'd10, "the accesses stop after changing the mode" );
        assert_msg( bad==0, "wrong data after changing the mode" );
    end
    pass();
end

endmodule
