/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1, byte_cen = 0;
reg x_rev, y_rev, swap;
reg [9:0] code;
reg [7:0] dc, rom_data;
wire [16:0] rom_addr;
wire [3:0] px;

jtargus_objrom uut(.*);

`ifdef ARGUS_GATE_TEST
reg [9:0] high_addr[0:1023];
reg [7:0] low_addr[0:2047];
reg [3:0] color[0:511];
`endif

task automatic tick(input [3:0] expected);
    #1 clk = 1;
    #1;
    if (px !== expected) $fatal(1,"Wrong pixel after rising edge");
    clk = 0;
    #1;
endtask

initial begin
    reg [3:0] x, y, expected_px;
    reg [16:0] expected_addr;
    reg [7:0] value;
    reg sel;
`ifdef ARGUS_GATE_TEST
    $readmemh("high.hex", high_addr);
    $readmemh("low.hex", low_addr);
    $readmemh("color.hex", color);
`endif
    {x_rev,y_rev,swap,code,dc,rom_data} = 0;
    tick(0);
    if (px !== 0) $fatal(1,"Reset pixel");
    rst = 0;
    byte_cen = 1;
    rom_data = 8'ha5;
    #1;
    if (px !== 0) $fatal(1,"Early capture");
    clk = 1;
    #1;
    if (px !== 4'ha) $fatal(1,"Missing byte capture");
    rom_data = 8'h3c;
    #1 clk = 0;
    #1;
    if (px !== 4'ha) $fatal(1,"Data changed on falling edge");
    for (int i=0; i<2097152; i++) begin
        {code,y_rev,x_rev,swap,dc} = i[20:0];
        x = x_rev ? 15-dc[3:0] : dc[3:0];
        y = y_rev ? 15-dc[7:4] : dc[7:4];
        expected_addr = {code,7'b0} + (x[3] ? 17'd64 : 0) + 17'(y)*4 + 17'(x[2:1]);
        sel = swap ? !dc[0] : dc[0];
        value = code[7:0] ^ dc;
        expected_px = sel ? value[3:0] : value[7:4];
`ifdef ARGUS_GATE_TEST
        if ({expected_addr,sel} !== {high_addr[code],low_addr[{y_rev,x_rev,swap,dc}]})
            $fatal(1,"Unexpected wiring at %h",i);
        if (expected_px !== color[{sel,value}]) $fatal(1,"Unexpected IC64 output");
`endif
        byte_cen = 1;
        rom_data = value;
        #1;
        if (rom_addr !== expected_addr) $fatal(1,"Late ROM address");
        tick(expected_px);
        if (rom_addr !== expected_addr || px !== expected_px)
            $fatal(1,"Pattern %h, count %h, control %b",code,dc,{y_rev,x_rev,swap});
        byte_cen = 0;
        rom_data = ~value;
        #1;
        if (px !== expected_px) $fatal(1,"Transparent IC63 latch");
        dc[0] = !dc[0];
        #1;
        if (rom_addr !== expected_addr || px !== (sel ? value[7:4] : value[3:0]))
            $fatal(1,"Late DC0 selection");
        swap = !swap;
        #1;
        if (rom_addr !== expected_addr || px !== expected_px) $fatal(1,"Late swap selection");
        swap = !swap;
        tick(sel ? value[7:4] : value[3:0]);
        if (rom_addr !== expected_addr || px !== (sel ? value[7:4] : value[3:0]))
            $fatal(1,"Unstable byte or reversed nibble");
    end
    rst = 1;
    byte_cen = 1;
    rom_data = 8'hff;
    tick(0);
    if (px !== 0) $fatal(1,"Capture during reset");
    $display("PASS Argus 1024 object patterns x 256 positions x 8 control states");
    $finish;
end

endmodule
