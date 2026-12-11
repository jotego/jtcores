`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

reg  clk=0, clk24=0, clk96=0, rst=1, rst24=1, rst96=1, hold=0;
wire rst_h, rst24_h, rst96_h;
integer k;

always #5.2  clk   = ~clk;
always #20.8 clk24 = ~clk24;
always #5.2  clk96 = ~clk96;

jtframe_rsthold uut(
    .rst     ( rst     ),
    .clk     ( clk     ),
    .hold    ( hold    ),
    .rst_h   ( rst_h   ),
    .rst24   ( rst24   ),
    .clk24   ( clk24   ),
    .rst24_h ( rst24_h ),
    .rst96   ( rst96   ),
    .clk96   ( clk96   ),
    .rst96_h ( rst96_h )
);

initial begin
    repeat(10) @(posedge clk);
    hold = 1;
    repeat(4) @(posedge clk);
    rst = 0; rst24 = 0; rst96 = 0;
    for( k=0; k<200; k=k+1 ) begin
        @(posedge clk);
        assert_msg( rst_h && rst24_h && rst96_h, "a reset was released during the erase" );
    end
    hold = 0;
    repeat(3) @(posedge clk96);
    #1 assert_msg( !rst96_h, "rst96 not released after the erase" );
    assert_msg( !rst_h, "rst not released after the erase" );
    repeat(3) @(posedge clk24);
    #1 assert_msg( !rst24_h, "rst24 not released after the erase" );
    pass();
end

initial begin
    #100000 fail();
end

endmodule
