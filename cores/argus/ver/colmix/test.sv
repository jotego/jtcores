/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg  [11:0] background, magnitude;
reg  [ 2:0] subtract;
reg         bg_en, obj_en;
wire [11:0] px;

jtargus_adder uut(.*);

`ifdef ARGUS_GATE_TEST
`include "colmix.vh"
`endif

function automatic [3:0] channel(input [3:0] a, d, input bit minus, bg, obj);
    integer value;
    begin
        value = bg ? int'(a) : 0;
        if (obj) value = minus ? value - int'(d) : value + int'(d);
        if (value < 0) value = 0;
        if (value > 15) value = 31 - value;
        channel = value[3:0];
    end
endfunction

initial begin
`ifdef ARGUS_GATE_TEST
    for (int i=0; i<2**29; i++) begin
        {bg_en, obj_en, subtract, background, magnitude} = i[28:0];
        #1;
        if (px !== gate_px)
            $fatal(1, "FAIL vector %h got %h KiCad %h", i, px, gate_px);
    end
    $display("PASS Argus 536870912 mixer inputs against the video schematic");
`else
    $dumpfile("test.lxt");
    $dumpvars;
    $dumpon;
    for (int i=0; i<2048; i++) begin
        {bg_en, obj_en} = i[10:9];
        subtract   = {i[2], i[5], i[8]};
        background = {i[1:0], i[8:7], ~i[4:1], i[7:4]};
        magnitude  = {i[6:3], i[0], i[8:6], i[3:0]};
        #1;
        for (int j=0; j<3; j++) begin
            if (px[4*j+:4] !== channel(background[4*j+:4], magnitude[4*j+:4], subtract[j], bg_en, obj_en))
                $fatal(1, "FAIL vector %h channel %d got %h", i, j, px);
        end
    end
    $display("PASS Argus 2048 mixer combinations per channel");
`endif
    $finish;
end

endmodule
