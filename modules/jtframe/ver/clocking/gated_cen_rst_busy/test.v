`timescale 1ns/1ps

// A CPU waiting for the SDRAM keeps busy high during the ROM download, while
// the core is in reset. The cen must still pulse during reset, so the chips
// that share it load their reset values, and stop while busy is high after it
module test;

`include "test_tasks.vh"

reg clk=0, rst=1, busy=1;
wire [1:0] cen;
integer in_rst=0, after=0;

always #10.4 clk=~clk;

always @(posedge clk) begin
    if( cen[0] &&  rst ) in_rst <= in_rst+1;
    if( cen[0] && !rst ) after  <= after+1;
end

initial begin
    repeat(2000) @(posedge clk);
    rst <= 0;
    repeat(2000) @(posedge clk);
    assert_msg( in_rst>100, "no cen during reset while busy" );
    assert_msg( after==0,   "cen while busy after reset" );
    busy <= 0;
    repeat(2000) @(posedge clk);
    assert_msg( after>100, "no cen after busy went low" );
    pass();
end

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
