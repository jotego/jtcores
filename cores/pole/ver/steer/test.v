/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns / 1ps

// jtpole_steer unit test. A model of the 53XX mode 0 counts the rising
// edges of st_clk, up while st_dir is high, and restarts from zero while it
// is in reset (clr). Checks the direction of each source (dial quadrature,
// D-pad), a reversal in the middle of a pulse and the D-pad
// rate. No pulse may start while the 53XX
// is stopped (run low), and a 53XX reset (clr) drops the pending units.
// Inputs change on the falling clock edge.

module test;

localparam PERIOD = 10, DPAD = 50;

reg         clk = 0, rst = 1, clr = 0, run = 1, left = 1, right = 1;
reg  [ 1:0] dial_x = 0;
wire        st_clk, st_dir;
integer     cnt = 0, edges = 0, errors = 0;

always #5 clk = ~clk;

// the 53XX reads R0 and R4 at different instructions, after both changed
reg st_clk_l = 0;
always @(posedge clk) begin
    st_clk_l <= st_clk;
    if( clr ) cnt = 0;
    else if( st_clk && !st_clk_l ) begin
        cnt   = cnt + (st_dir ? 1 : -1);
        edges = edges + 1;
    end
end

// one quadrature step. Right is jtframe_dial's decrement sequence
task step(input integer dir);
    begin
        @(negedge clk);
        if( dir > 0 ) case( dial_x )
            2'b00: dial_x = 2'b10; 2'b10: dial_x = 2'b11;
            2'b11: dial_x = 2'b01; 2'b01: dial_x = 2'b00;
        endcase else case( dial_x )
            2'b00: dial_x = 2'b01; 2'b01: dial_x = 2'b11;
            2'b11: dial_x = 2'b10; 2'b10: dial_x = 2'b00;
        endcase
    end
endtask

task check(input integer got, input integer exp, input [8*48-1:0] msg);
    begin
        if( got != exp ) begin
            errors = errors + 1;
            $display("FAIL: %0s: %0d, expected %0d", msg, got, exp);
        end
    end
endtask

task expect_cnt(input integer exp, input [8*48-1:0] msg);
    begin
        repeat(2000) @(posedge clk);
        check( cnt, exp, msg );
    end
endtask

task dpad_left;
    begin
        @(negedge clk); left = 0;
        repeat(2*DPAD+5) @(posedge clk);
        @(negedge clk); left = 1;
    end
endtask

integer e0;

initial begin
    repeat(3) @(posedge clk);
    rst = 0;
    step( 1); step( 1);
    expect_cnt( 2, "dial right" );
    step(-1);
    expect_cnt( 1, "dial left" );
    // reversal while a pulse is high: the pulse ends, the reversal follows
    step( 1);
    repeat(PERIOD+5) @(posedge clk);
    step(-1); step(-1);
    expect_cnt( 0, "dial reversal in the middle of a pulse" );
    // D-pad: one unit at once, then one every DPAD clocks
    @(negedge clk); right = 0;
    repeat(2*DPAD+5) @(posedge clk);
    @(negedge clk); right = 1;
    expect_cnt( 3, "D-pad right" );
    @(negedge clk); left = 0;
    repeat(5) @(posedge clk);
    @(negedge clk); left = 1;
    expect_cnt( 2, "short D-pad left press" );
    // no pulse while the 53XX is stopped, and turns during a pause are lost
    @(negedge clk); run = 0;
    step( 1); step( 1);
    dpad_left;
    repeat(1000) @(posedge clk);
    check( cnt, 2, "count during a pause" );
    @(negedge clk); run = 1;
    expect_cnt( 2, "count after the pause" );
    // a 53XX reset drops the pending units: eight steps at once, then reset
    // after the first pulse
    for( e0=0; e0<8; e0=e0+1 ) step( 1);
    repeat(PERIOD+5) @(posedge clk);
    @(negedge clk); clr = 1;
    repeat(20) @(posedge clk);
    @(negedge clk); clr = 0;
    expect_cnt( 0, "count after a 53XX reset" );
    step(-1);
    expect_cnt( -1, "dial after the reset" );
    if( errors==0 ) $display("PASS"); else $display("FAIL");
    $finish;
end

jtpole_steer #(.PERIOD(PERIOD),.DPAD_PERIOD(DPAD)) uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .clr        ( clr       ),
    .run        ( run       ),
    .left       ( left      ),
    .right      ( right     ),
    .dial_x     ( dial_x    ),
    .st_clk     ( st_clk    ),
    .st_dir     ( st_dir    )
);

endmodule
