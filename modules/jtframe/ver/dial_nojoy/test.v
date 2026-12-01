/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

// jtframe_dial with and without JTFRAME_DIAL_NOJOY. Run by simunit with
// DIAL_DEFAULT (joystick emulation on) and JTFRAME_DIAL_NOJOY:
// - buttons 2 and 3 (joystick bits 5, 6) turn the dial only without NOJOY
// - the spinner turns it in both cases


module test;

reg        clk=0, rst=1;
reg        lhbl=0, lvbl=0;
reg  [9:0] joy1=10'h3ff;
reg  [8:0] spin1=0;
wire [1:0] dial_x, dial_y;
integer    hcnt=0, vcnt=0, changes=0, errors=0;
reg  [1:0] dial_l=0;

always #10 clk = ~clk;

// 64-clock lines, 16 blank; 32-line frames, 4 blank
always @(posedge clk) begin
    hcnt <= hcnt==63 ? 0 : hcnt+1;
    if( hcnt==63 ) vcnt <= vcnt==31 ? 0 : vcnt+1;
    lhbl <= hcnt >= 16;
    lvbl <= vcnt >= 4;
    dial_l <= dial_x;
    if( !rst && dial_l != dial_x ) changes <= changes + 1;
end

task wait_frames(input integer n);
    integer k;
    for( k=0; k<n; k=k+1 ) begin
        @(posedge lvbl);
    end
endtask

task check(input [8*24-1:0] what, input expect_moves);
    if( (changes!=0) != expect_moves ) begin
        $display("FAIL: %0s: %0d dial changes, expected %0s", what, changes,
            expect_moves ? "some" : "none");
        errors = errors + 1;
    end else
        $display("%0s: %0d dial changes", what, changes);
endtask

initial begin
    // a change of the spinner strobe deselects the mouse (no reset there)
    repeat(10) @(posedge clk); spin1[7] = 1;
    repeat(10) @(posedge clk); spin1[7] = 0;
    repeat(100) @(posedge clk);
    rst = 0;
    wait_frames(2);
    // spinner (it also clears the dial counters, which have no reset)
    changes = 0;
    repeat(10) begin
        spin1[8] = ~spin1[8];
        wait_frames(1);
    end
    check("spinner", 1);
    wait_frames(4);
    // buttons 2 and 3, one at a time
    changes = 0;
    joy1[5] = 0; wait_frames(4); joy1[5] = 1; wait_frames(1);
    joy1[6] = 0; wait_frames(4); joy1[6] = 1; wait_frames(1);
`ifdef JTFRAME_DIAL_NOJOY
    check("buttons", 0);
`else
    check("buttons", 1);
`endif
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
    .joystick1  ( joy1      ),
    .joystick2  ( 10'h3ff   ),
    .spinner_1  ( spin1     ),
    .spinner_2  ( 9'd0      ),
    .sensty     ( 2'd1      ),
    .ana_x1     ( 8'd0      ),
    .ana_x2     ( 8'd0      ),
    .raw        ( 1'b0      ),
    .reverse    ( 1'b0      ),
    .dial_x     ( dial_x    ),
    .dial_y     ( dial_y    )
);

endmodule
