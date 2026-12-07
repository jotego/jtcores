/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

// jtframe_dial with JTFRAME_DIAL_ANA: the X axis of the left analogue stick
// turns the dial at a rate proportional to the stick beyond the dead zone
// (16), up to the joystick emulation rate of sensty (8, 6, 2 or 4 steps per
// frame for sensty 1, 0, 2, 3). Checks the rate at full and half scale,
// fractions that carry over frames, the dead zone, a centred stick, the
// direction (right is the decrement sequence, as a positive mouse dx), the
// reverse option, sensty and the second player's stick. With
// JTFRAME_DIAL_ANA_QUAD the rate grows with the square of the stick instead.

module test;

reg        clk=0, rst=1;
reg        lhbl=0, lvbl=0, reverse=0;
reg  [1:0] sensty=1;
reg  [7:0] ana1=0, ana2=0;
reg  [8:0] spin1=0, spin2=0;
wire [1:0] dial_x, dial_y;
integer    hcnt=0, vcnt=0, cnt_x=0, cnt_y=0, errors=0;
reg  [1:0] dial_xl=0, dial_yl=0;

always #10 clk = ~clk;

// 64-clock lines, 16 blank; 32-line frames, 4 blank
always @(posedge clk) begin
    hcnt <= hcnt==63 ? 0 : hcnt+1;
    if( hcnt==63 ) vcnt <= vcnt==31 ? 0 : vcnt+1;
    lhbl <= hcnt >= 16;
    lvbl <= vcnt >= 4;
end

// quadrature decoder: the increment sequence 00-01-11-10 counts up
function integer qstep(input [1:0] last, input [1:0] now);
    case( {last, now} )
        4'b00_01, 4'b01_11, 4'b11_10, 4'b10_00: qstep =  1;
        4'b00_10, 4'b10_11, 4'b11_01, 4'b01_00: qstep = -1;
        default: qstep = 0;
    endcase
endfunction

always @(posedge clk) begin
    dial_xl <= dial_x;
    dial_yl <= dial_y;
    if( !rst ) begin
        cnt_x <= cnt_x + qstep(dial_xl, dial_x);
        cnt_y <= cnt_y + qstep(dial_yl, dial_y);
    end
end

task wait_frames(input integer n);
    integer k;
    for( k=0; k<n; k=k+1 ) @(posedge lvbl);
endtask

// hold the stick for n frames, centre it and count the steps
task turn(input [7:0] v, input integer n, input integer exp, input integer tol,
          input [8*40-1:0] msg);
    integer c0;
    begin
        c0 = cnt_x;
        @(negedge lhbl); ana1 = v;
        wait_frames(n);
        @(negedge lhbl); ana1 = 0;
        wait_frames(2);
        if( cnt_x-c0 < exp-tol || cnt_x-c0 > exp+tol ) begin
            $display("FAIL: %0s: %0d steps, expected %0d", msg, cnt_x-c0, exp);
            errors = errors + 1;
        end else
            $display("%0s: %0d steps", msg, cnt_x-c0);
    end
endtask

initial begin
    // the dial counters have no reset: a spinner change clears them, as in
    // the dial_nojoy test
    repeat(10) @(posedge clk); spin1[8] = 1; spin2[8] = 1;
    repeat(100) @(posedge clk);
    rst = 0;
    wait_frames(4);
    cnt_x = 0;
    cnt_y = 0;
    // sensty 1: 8 steps per frame at full scale. Right decrements
`ifdef JTFRAME_DIAL_ANA_QUAD
    // the rate grows with the square of the stick beyond the dead zone
    turn(8'h7f, 10, -78, 2, "full right, sensty 1");
    turn(8'h80, 10,  80, 1, "full left, sensty 1");
    turn(8'd72, 10, -20, 1, "half right: a quarter of the rate");
    // 28 beyond the dead zone: 8/16 steps per frame, kept across frames
    turn(8'd44, 28, -14, 1, "slow right, fractions carry over");
    // 4 beyond the dead zone: 8/784 steps per frame
    turn(8'd20, 28,   0, 0, "slight tilt");
`else
    turn(8'h7f, 10, -79, 2, "full right, sensty 1");
    turn(8'h80, 10,  80, 1, "full left, sensty 1");
    turn(8'd72, 10, -40, 1, "half right");
    // 4 beyond the dead zone: 8*4/112 steps per frame, kept across frames
    turn(8'd20, 28,  -8, 1, "slow right, fractions carry over");
`endif
    turn(8'd16, 20,   0, 0, "dead zone");
    turn(8'h00, 10,   0, 0, "centred stick");
    // sensty 2: 2 steps per frame
    sensty = 2;
    turn(8'h80, 10,  20, 1, "full left, sensty 2");
    sensty = 1;
    reverse = 1;
    turn(8'h80, 10, -80, 1, "full left, reversed");
    reverse = 0;
    // the second player's stick turns dial_y only
    @(negedge lhbl); ana2 = 8'h80;
    wait_frames(5);
    @(negedge lhbl); ana2 = 0;
    wait_frames(2);
    if( cnt_y < 39 || cnt_y > 41 ) begin
        $display("FAIL: second stick: %0d steps, expected 40", cnt_y);
        errors = errors + 1;
    end
    if( errors==0 ) $display("PASS"); else $display("FAIL");
    $finish;
end

jtframe_dial uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .lhbl       ( lhbl      ),
    .lvbl       ( lvbl      ),
    .mouse_st   ( 1'b0      ),
    .mouse_dx   ( 9'd0      ),
    .mouse_dy   ( 9'd0      ),
    .joystick1  ( 10'h3ff   ),
    .joystick2  ( 10'h3ff   ),
    .spinner_1  ( spin1     ),
    .spinner_2  ( spin2     ),
    .sensty     ( sensty    ),
    .ana_x1     ( ana1      ),
    .ana_x2     ( ana2      ),
    .raw        ( 1'b0      ),
    .reverse    ( reverse   ),
    .dial_x     ( dial_x    ),
    .dial_y     ( dial_y    )
);

endmodule
