/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-12-2026 */

`timescale 1ns/1ps

module test;

reg        clk=0, rst=1, lvbl=1, button=1;
reg  [7:0] trigger=0, ana=0;
wire [7:0] value;

always #5 clk = ~clk;

task check_frame(input [7:0] expected);
begin
    @(negedge clk) lvbl = 1;
    @(negedge clk) lvbl = 0;
    @(negedge clk);
    if( value !== expected )
        $fatal(1,"trigger=%d stick=%d button=%b expected=%d got=%d",trigger,ana,button,expected,value);
end
endtask

initial begin
    check_frame(0);
    rst = 0;
    trigger = 15;
    ana = 64;
    check_frame(72);
    ana = 0;
    button = 0;
    check_frame(16);
    button = 1;
    check_frame(0);
    trigger = 16;
    check_frame(9);
    button = 0;
    trigger = 128;
    repeat(10) check_frame(72);
    trigger = 255;
    check_frame(144);
    button = 1;
    trigger = 0;
    check_frame(0);
    $display("PASS");
    $finish;
end

jtpole_pedal uut(
    .rst     ( rst     ),
    .clk     ( clk     ),
    .lvbl    ( lvbl    ),
    .button  ( button  ),
    .trigger ( trigger ),
    .ana     ( ana     ),
    .value   ( value   )
);

endmodule
