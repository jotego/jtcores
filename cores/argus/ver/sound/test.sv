/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1, snd_cs = 0, flip_cs = 0;
reg [7:0] data = 0;
reg [15:0] addr;
reg mreq_n, iorq_n, rd_n;
wire [7:0] command, din;
wire rom_cs, ram_cs, latch_cs, ym_cs, flip, snd_rst;
wire [3:0] selects = {rom_cs, ram_cs, latch_cs, ym_cs};
integer i;

jtargus_flip uut_flip(.d7(data[7]), .*);
jtargus_ctrl uut_ctrl(.din(data), .*);
jtargus_sndbus uut_bus(.rom_data(8'h12), .ram_data(8'h34), .status(8'h56), .*);

task tick;
    begin
        #5 clk = 1;
        #5 clk = 0;
    end
endtask

task check;
    input [3:0] cs;
    input [7:0] value;
    begin
        #1;
        if (selects !== cs || din !== value)
            $fatal(1,"FAIL audio address %h selects %b data %h",addr,selects,din);
    end
endtask

initial begin
    tick();
    if (!snd_rst || flip || command!==0) $fatal(1,"FAIL power up");
    rst = 0;
    snd_cs = 1;
    data = 8'h11;
    tick();
    data = 8'ha7;
    tick();
    if (command!==0 || snd_rst) $fatal(1,"FAIL early command");
    snd_cs = 0;
    flip_cs = 1;
    data = 8'h90;
    tick();
    if (command!==8'ha7 || flip || snd_rst) $fatal(1,"FAIL command release");
    flip_cs = 0;
    data = 0;
    tick();
    if (!flip || !snd_rst || command!==8'ha7) $fatal(1,"FAIL flip and reset");
    flip_cs = 1;
    data = 8'h80;
    tick();
    flip_cs = 0;
    tick();
    if (!flip || snd_rst || command!==8'ha7) $fatal(1,"FAIL sound restart");
    for (i=0;i<65536;i=i+1) begin
        addr = i[15:0];
        mreq_n = 0;
        iorq_n = 1;
        rd_n = 0;
        if (i<32768) check(8,8'h12);
        else if (i<49152) check(4,8'h34);
        else check(2,8'ha7);
        rd_n = 1;
        check(i<32768 ? 8 : i<49152 ? 4 : 0,8'hff);
        mreq_n = 1;
        iorq_n = 0;
        check(!addr[7] ? 1 : 0,8'hff);
        rd_n = 0;
        check(!addr[7] ? 1 : 0,!addr[7] ? 8'h56 : 8'hff);
        iorq_n = 1;
        check(0,8'hff);
    end
    snd_cs = 1;
    data = 8'hff;
    tick();
    rst = 1;
    tick();
    snd_cs = 0;
    rst = 0;
    tick();
    if (command!==0 || flip || snd_rst) $fatal(1,"FAIL stale command");
    $display("PASS Argus sound selects, mirrors, command and control latches");
    $finish;
end

endmodule
