/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1;
reg [1:0] div = 0;
reg [2:0] ym_div = 0;
reg [7:0] rom[0:255];
reg [7:0] rom_data, command = 8'ha7;
wire [13:0] rom_addr;
wire [7:0] psg_a, psg_b, psg_c, st_dout;
wire signed [15:0] fm;
wire sample, rom_cs;
wire cen = div == 2;
wire ym_cen = ym_div == 7;
integer pc = 0, changes = 0;
reg [7:0] last_a;
reg mirror = 0;

jtargus_sound uut(.*);

always #5 clk = ~clk;

always @(posedge clk) begin
    div <= cen ? 0 : div + 1'd1;
    ym_div <= ym_div + 1'd1;
    if (rom_cs) rom_data <= rom[rom_addr[7:0]];
    if (rst) begin
        changes <= 0;
        mirror <= 0;
        last_a <= 0;
    end else begin
        if (cen && uut.ram_cs && !uut.rd_n && uut.addr == 16'hbfff) begin
            if (uut.din !== command) $fatal(1,"FAIL command and RAM mirror");
            mirror <= 1;
        end
        if (ym_cen && mirror) begin
            if (psg_a != last_a) changes <= changes + 1;
            last_a <= psg_a;
        end
    end
end

task automatic emit(input [7:0] data);
    begin
        rom[pc] = data;
        pc = pc + 1;
    end
endtask

task automatic ym_write(input [7:0] index, value);
    begin
        emit(8'h3e); emit(index); emit(8'hd3); emit(8'h00);
        emit(8'h3e); emit(value); emit(8'hd3); emit(8'h01);
    end
endtask

initial begin
    emit(8'hf3);
    emit(8'h3a); emit(8'hff); emit(8'hff);
    emit(8'h32); emit(8'hff); emit(8'h87);
    emit(8'h3a); emit(8'hff); emit(8'hbf);
    ym_write(0,4);
    ym_write(1,0);
    ym_write(7,8'h3e);
    ym_write(8,15);
    emit(8'h76);
    repeat (2) begin
        repeat (512) @(negedge clk);
        rst = 0;
        repeat (30000) @(negedge clk);
        if (!mirror || changes < 4) $fatal(1,"FAIL PSG changes %0d, RAM mirror %b",changes,mirror);
        rst = 1;
        command = ~command;
    end
    $display("PASS Argus audio command, mirrored RAM and PSG tone after reset");
    $finish;
end

endmodule
