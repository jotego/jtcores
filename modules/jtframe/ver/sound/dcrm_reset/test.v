`timescale 1ns/1ps

// An unsigned input sits at its idle level during reset. The output must stay
// at zero when the reset ends, and still follow a later step
module test;

`include "test_tasks.vh"

reg clk=0, rst=1, sample=0;
reg  [7:0] din=8'h80;
wire signed [7:0] dout;
integer k, top=0;

always #10 clk=~clk;
always @(posedge clk) sample <= ~sample;

initial begin
    repeat(100) @(posedge clk);
    rst <= 0;
    for( k=0; k<2000; k=k+1 ) begin
        @(posedge clk);
        if( dout>top || -dout>top ) top = dout>0 ? dout : -dout;
    end
    assert_msg( top<=1, "output jumps when the reset ends" );
    din <= 8'hc0;
    repeat(10) @(posedge clk);
    assert_msg( dout>32, "a step after the reset does not show" );
    pass();
end

jtframe_dcrm #(.SW(8),.SIGNED_INPUT(0)) uut(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .sample ( sample    ),
    .din    ( din       ),
    .dout   ( dout      )
);

initial begin
    $dumpfile("test.lxt");
    $dumpvars;
    $dumpon;
end

endmodule
