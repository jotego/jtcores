/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1, start = 0, cen = 0, busak_n = 1;
wire busrq_n, list_we;
wire [12:0] dma_addr;
wire [9:0] list_addr;
reg [3:0] ic84, ic97, ic83;
wire ic58 = !(ic84[2:0] == 7 && !ic84[3]);
wire phase_f = ic84 == 4'hf;
wire load84_n = !phase_f;
wire carry97 = phase_f && (&ic97);
reg [1023:0] visited;
integer count, cycles;

jtargus_objdma uut(.*);

reg [12:0] ram_q;
always @(posedge clk) ram_q <= busak_n ? 13'h0000 : dma_addr;

task automatic step;
    #2;
    if (list_we) begin
        if (ram_q !== dma_addr) $fatal(1, "FAIL stale RAM data");
        if (rst || busak_n || busrq_n || !cen) $fatal(1, "FAIL ownership");
        if (dma_addr !== {2'b10, ic83[2:0], ic97, ic84}) $fatal(1, "FAIL counter source");
        if (list_addr !== {ic83[2:0], ic97, ic84[2:0]}) $fatal(1, "FAIL list compaction");
        if (visited[list_addr] || ic84 < 11) $fatal(1, "FAIL overwritten byte");
        if (count == 479 && !(carry97 && (&ic83))) $fatal(1, "FAIL last carry");
        visited[list_addr] = 1;
        count++;
        if (carry97) ic83 = ic83 + 4'd1;
        if (phase_f) ic97 = ic97 + 4'd1;
        if (!load84_n) ic84 = 4'hb;
        else if (ic58) ic84 = ic84 + 4'd1;
    end
    clk = 1;
    #2 clk = 0;
endtask

task automatic launch;
    busak_n = 1;
    visited = 0;
    count = 0;
    ic83 = 4'ha;
    ic97 = 0;
    ic84 = 4'hb;
    start = 1;
    step();
    start = 0;
    repeat (11) step();
    if (busrq_n || count != 0) $fatal(1, "FAIL grant wait");
    busak_n = 0;
    cen = 1;
    step();
    if (count != 0) $fatal(1, "FAIL synchronous RAM latency");
endtask

initial begin
    step();
    rst = 0;
    launch();
    repeat (40) step();
    if (count != 20) $fatal(1, "FAIL synchronous RAM turnaround");
    rst = 1;
    step();
    if (!busrq_n || list_we) $fatal(1, "FAIL reset during copy");
    rst = 0;
    for (int period = 1; period <= 5; period++) begin
        launch();
        cycles = 0;
        while (!busrq_n && cycles < 3000) begin
            cen = cycles % period == 0;
            busak_n = cycles >= 125 && cycles < 131;
            start = cycles == 37;
            step();
            cycles++;
        end
        if (!busrq_n || count != 480 || list_we) $fatal(1, "FAIL transfer count");
        for (int i = 0; i < 1024; i++)
            if (visited[i] !== (i >= 256 && i % 8 >= 3)) $fatal(1, "FAIL slot %d", i);
        repeat (8) step();
        if (count != 480 || !busrq_n) $fatal(1, "FAIL release");
    end
    $display("PASS Argus 96 records, five slots per record, grant pauses, abort and restart");
    $finish;
end

endmodule
