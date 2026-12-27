/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns / 1ps

// jtpole_stick unit test: for every stick value, the word read by sub1 has
// the Spinner setting of the DIP switch in bit 15, zeros in bits 14-8 and the heading in bits 7-0:
// 0 within the dead zone (+-4), otherwise d*d*37/4096 (at most 127) for the d
// steps beyond the dead zone, with the opposite sign (right is a negative heading).

module test;

reg         clk = 0, spinner = 0;
reg  [ 7:0] ana_x = 0;
wire [15:0] dout;
integer     i, a, d, exp, errors = 0;

always #5 clk = ~clk;

// the word is registered: compare after a clock edge
task settle;
    begin @(posedge clk); #1; end
endtask

initial begin
    for( i=0; i<512; i=i+1 ) begin
        spinner = i[8];
        ana_x   = i[7:0];
        a       = $signed(ana_x);
        d       = a > 4 ? a-4 : a < -4 ? -(a+4) : 0;
        exp     = (d*d*37)/4096;
        if( exp > 127 ) exp = 127;
        if( a > 0 ) exp = -exp;
        settle;
        if( dout[15] !== spinner || dout[14:8] !== 0 || $signed(dout[7:0]) !== exp ) begin
            errors = errors + 1;
            if( errors < 10 ) $display("FAIL: spinner=%0d stick=%0d: %04X, expected heading %0d", spinner, a, dout, exp);
        end
    end
    // a few values by hand
    spinner = 0;
    ana_x = 8'h7f; settle; if( dout !== 16'h0081 ) begin errors = errors + 1; $display("FAIL: full right %04X", dout); end
    ana_x = 8'h80; settle; if( dout !== 16'h007f ) begin errors = errors + 1; $display("FAIL: full left %04X", dout); end
    ana_x = 8'h44; settle; if( dout !== 16'h00db ) begin errors = errors + 1; $display("FAIL: half right %04X", dout); end
    ana_x = 8'h10; settle; if( dout !== 16'h00ff ) begin errors = errors + 1; $display("FAIL: slight right %04X", dout); end
    ana_x = 8'hfc; settle; if( dout !== 16'h0000 ) begin errors = errors + 1; $display("FAIL: 4 left %04X", dout); end
    if( errors==0 ) $display("PASS"); else $display("FAIL");
    $finish;
end

jtpole_stick uut(
    .clk    ( clk     ),
    .spinner( spinner ),
    .ana_x  ( ana_x ),
    .dout   ( dout  )
);

endmodule
