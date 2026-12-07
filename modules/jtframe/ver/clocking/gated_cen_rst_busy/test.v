`timescale 1ns/1ps

// A CPU waiting for the SDRAM keeps busy high during the ROM download, while
// the core is in reset. The cen must still pulse during reset, so the chips
// that share it load their reset values, and stop while busy is high after it.
// The game sees the reset through jtframe_rsthold, as in game_sdram.v, and
// the reset is released at several clock phases of the fractional divider
module test;

`include "test_tasks.vh"

localparam TRIALS=24;

reg clk=0, rst=1, busy=1;
wire rst_h;
wire [1:0] cen;
integer in_rst=0, after=0, k;

always #10.4 clk=~clk;

always @(posedge clk) begin
    if( cen[0] &&  rst_h ) in_rst <= in_rst+1;
    if( cen[0] && !rst_h ) after  <= after+1;
end

initial begin
    for( k=0; k<TRIALS; k=k+1 ) begin
        rst <= 1;
        repeat(1000+k) @(posedge clk);
        rst <= 0;
        repeat(200) @(posedge clk);
    end
    assert_msg( in_rst>100, "no cen during reset while busy" );
    assert_msg( after==0,   "cen while busy after reset" );
    busy <= 0;
    repeat(2000) @(posedge clk);
    assert_msg( after>100, "no cen after busy went low" );
    pass();
end

jtframe_rsthold u_hold(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .hold   ( 1'b0      ),
    .rst_h  ( rst_h     ),
    .rst24  ( 1'b0      ),
    .clk24  ( clk       ),
    .rst24_h(           )
);

jtframe_gated_cen #(.W(2),.NUM(9721),.DEN(65177),.MFREQ(48000)) uut(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .busy   ( busy      ),
    .cen    ( cen       ),
    .fave   (           ),
    .fworst (           )
);

initial begin
    $dumpfile("test.lxt");
    $dumpvars;
    $dumpon;
end

endmodule
