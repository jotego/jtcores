// SPDX-License-Identifier: GPL-3.0-or-later
// Check both devices through pins, including the last address and byte lanes.
`timescale 1ns/1ps
module memory_tb #(parameter real ACCESS=6.0);
    bit clk;
    always #5.2 clk = !clk;
    bit [1:0] cs = 3, dqm;
    bit [2:0] cmd = 7;
    bit [12:0] a;
    bit [15:0] data;
    wire [15:0] dq;
    assign dq = cmd == 3'b100 ? data : 16'hzzzz;
    for (genvar i=0; i<2; i++) begin : chips
        w9825g6kh #(.TCK(10.4), .ACCESS(ACCESS)) ram (
            .clk, .cke(1'b1), .cs_n(cs[i]), .ras_n(cmd[2]), .cas_n(cmd[1]), .we_n(cmd[0]),
            .addr(a), .ba(2'd3), .dqm, .dq
        );
    end

    task automatic issue(input bit [1:0] select_n, input bit [2:0] op,
                         input bit [12:0] addr, input bit [1:0] mask, input bit [15:0] word_in);
        @(negedge clk);
        cs = select_n;
        cmd = op;
        a = addr;
        dqm = mask;
        data = word_in;
        @(negedge clk);
        cs = 3;
        cmd = 7;
        dqm = 0;
    endtask

    task automatic readback(input bit [1:0] select_n, input bit [15:0] expected);
        issue(select_n, 5, 'h1ff, 0, 0);
        @(posedge clk); // CL2 data launches at N+1, valid by tAC.
        #(ACCESS - 0.1);
        if (dq === expected) $fatal(1, "SDRAM drove before tAC");
        #0.2;
        if (dq !== expected) $fatal(1, "SDRAM %b read %h expected %h", select_n, dq, expected);
        @(posedge clk);
        #2.9;
        if (dq !== expected) $fatal(1, "SDRAM violated tOH");
        @(posedge clk);
    endtask

    bit [17:0] address = '1;
    bit [1:0] mask_n;
    bit ce_n = 1, oe_n = 1, we_n = 1, drive;
    wire [15:0] io;
    assign io = drive ? data : 16'hzzzz;
    is61wv25616 sram (.addr(address), .ce_n, .oe_n, .we_n, .mask_n, .dq(io), .fpga_drive(drive));

    initial begin
        repeat (12) @(posedge clk);
        issue(0, 2, 'h400, 0, 0); // precharge both devices
        repeat (2) begin
            issue(0, 1, 0, 0, 0);
            repeat (6) @(posedge clk);
        end
        issue(0, 0, 'h220, 0, 0); // mode, CL2, burst length 1
        issue(0, 3, 'h1fff, 0, 0);
        issue(2, 4, 'h1ff, 0, 'ha55a);
        issue(1, 4, 'h1ff, 0, 'hc33c);
        issue(2, 4, 'h1ff, 1, 'h1234);
        readback(2, 'h125a);
        readback(1, 'hc33c);

        ce_n = 0;
        drive = 1;
        data = 'hbeef;
        #5 we_n = 0;
        #10 we_n = 1;
        #5 mask_n = 2;
        data = 'h1234;
        #5 we_n = 0;
        #10 we_n = 1;
        #5 drive = 0;
        mask_n = 0;
        oe_n = 0;
        #6.4;
        if (io[15:8] === 8'hbe) $fatal(1, "SRAM drove before byte enable");
        #3.7;
        if (io !== 16'hbe34) $fatal(1, "SRAM read %h", io);
        oe_n = 1;
        #4.1 drive = 1;
        #1;
        $display("PASS Game Bub memory tAC=%0.1f ns", ACCESS);
        $finish;
    end
endmodule
