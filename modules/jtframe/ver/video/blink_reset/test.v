`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

localparam K=16;

reg        clk=0, rst=1, vs=0;
wire       blink;
reg  [K-1:0] ref_seq, seq;
integer    j;

jtframe_blink uut(
    .rst    ( rst     ),
    .clk    ( clk     ),
    .vs     ( vs      ),
    .en     ( 1'b1    ),
    .blink  ( blink   )
);

always #10 clk = ~clk;

task frame;
    begin
        repeat(7) @(posedge clk);
        #1 vs = 1;
        repeat(3) @(posedge clk);
        #1 vs = 0;
    end
endtask

task record(output [K-1:0] s);
    integer k;
    begin
        for( k=0; k<K; k=k+1 ) begin
            frame;
            repeat(2) @(posedge clk);
            #1 s[k] = blink;
        end
    end
endtask

initial begin
    repeat(5) @(posedge clk);
    #1 rst = 0;
    record(ref_seq);
    assert_msg( ref_seq==16'h5555 || ref_seq==16'haaaa, "blink must toggle every frame");
    for( j=0; j<6; j=j+1 ) begin
        repeat(j+1) frame;    // a different number of frames, odd or even, before the reset
        #1 rst = 1;
        repeat(j+2) @(posedge clk);
        #1 rst = 0;
        record(seq);
        assert_msg( seq==ref_seq, "blink after reset must match the first run");
    end
    pass();
end

endmodule
