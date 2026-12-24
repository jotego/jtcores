/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1, cen = 1;
reg x0 = 0, fx = 0, pos_clk = 0, inhibit = 0, keep = 0, qualify = 0;
reg [3:0] px = 0;
reg [7:0] da = 0, db = 0;
wire [7:0] vl;
wire [1:0] drive, we;

jtargus_objpair uut(.*);

`ifdef ARGUS_GATE_TEST
reg row_sel, pos_window, x8, ld1;
`include "pair.vh"
`endif

task automatic tick;
    #1 clk = 1;
    #1 clk = 0;
    #1;
endtask

task automatic observe(input [7:0] expected);
    if (vl !== expected) $fatal(1, "FAIL VL %h expected %h", vl, expected);
`ifdef ARGUS_GATE_TEST
    if (vl !== gate_vl) $fatal(1, "FAIL VL %h schematic %h", vl, gate_vl);
`endif
endtask

`ifndef ARGUS_GATE_TEST
initial begin
    $dumpfile("test.lxt");
    $dumpvars;
    $dumpon;
end
`endif

initial begin
    tick();
    rst = 0;
    inhibit = 1;
    for (int i = 0; i < 131072; i++) begin
        keep = 1;
        {fx,db,da} = i[16:0];
        #1;
        x0 = 1;
        tick();
        observe(fx ? i[15:8] : i[7:0]);
        if (drive !== 0 || we !== 0) $fatal(1, "FAIL read controls");
        keep = 0;
        {db,da} = ~i[15:0];
        tick();
        observe(fx ? i[15:8] : i[7:0]);
        if (drive !== 0 || we !== 2'b11) $fatal(1, "FAIL clear controls");
        x0 = 0;
        #1;
        observe(fx ? i[7:0] : i[15:8]);
        tick();
    end
    for (int i = 0; i < 1024; i++) begin
        {x0,fx,pos_clk,inhibit,keep,qualify,px} = i[9:0];
        #1;
        for (int b = 0; b < 2; b++) begin
            if (drive[b] !== (!inhibit && (x0 ^ fx) == b[0])) $fatal(1, "FAIL bank %d", i);
            if (we[b] !== (!pos_clk && !(keep && !(drive[b] && qualify && px != 15))))
                $fatal(1, "FAIL write %d", i);
        end
    end
`ifdef ARGUS_GATE_TEST
    for (int i = 0; i < 4096; i++) begin
        {x0,fx,pos_clk,inhibit,row_sel,pos_window,x8,ld1,px} = i[11:0];
        keep = !(x0 && row_sel && !pos_window);
        qualify = x8 && ld1;
        #1;
        if (keep !== gate_keep || qualify !== gate_qualify)
            $fatal(1, "FAIL schematic qualification %d", i);
        if (drive !== gate_drive || we !== gate_we) $fatal(1, "FAIL schematic write %d", i);
        if (gate_ram_oe_n !== !inhibit || (!gate_ram_oe_n && gate_drive != 0))
            $fatal(1, "FAIL SRAM output enable %d", i);
        if (inhibit && row_sel && !pos_window && x0 && !pos_clk && (gate_drive != 0 || gate_we != 3))
            $fatal(1, "FAIL simultaneous clear %d", i);
    end
    $display("PASS Argus 4096 schematic states for SRAM output enable, transceivers and write strobes");
`endif
    inhibit = 1;
    keep = 1;
    for (int i = 0; i < 2; i++) begin
        fx = i[0];
        x0 = 0;
        tick();
        da = 8'h68;
        db = 8'h79;
        #1;
        x0 = 1;
        tick();
        observe(fx ? 8'h79 : 8'h68);
        cen = 0;
        x0 = 0;
        tick();
        observe(fx ? 8'h68 : 8'h79);
        cen = 1;
        da = 8'hca;
        db = 8'hdb;
        #1;
        x0 = 1;
        tick();
        if (vl !== (fx ? 8'h79 : 8'h68)) $fatal(1, "FAIL disabled falling edge");
        x0 = 0;
        tick();
        cen = 0;
        x0 = 1;
        tick();
        if (vl !== (fx ? 8'h79 : 8'h68)) $fatal(1, "FAIL disabled rising edge");
        cen = 1;
        tick();
        observe(fx ? 8'hdb : 8'hca);
    end
    $display("PASS Argus 131072 object pairs and 1024 write states");
    $finish;
end

endmodule
