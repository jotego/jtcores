// SPDX-License-Identifier: GPL-3.0-or-later
// ISSI IS61WV25616BLL-10, asynchronous 256K x 16. The two byte lanes
// share an address but qualify writes and release the bus independently.
`timescale 1ns/1ps
module is61wv25616 (
    input wire [17:0] addr,
    input wire ce_n, oe_n, we_n,
    input wire [1:0] mask_n,
    inout wire [15:0] dq,
    input wire fpga_drive
);
    realtime addr_changed, ce_start, wr_start;
    always @(addr) addr_changed = $realtime;
    always @(negedge ce_n) ce_start = $realtime;
    always @(negedge we_n) wr_start = $realtime;

    // Independent address and select paths. A read can drive the bus
    // before data is valid. Invalidate the previous word after tOH.
    wire [17:0] held, sampled;
    wire chip, chip_on, chip_off, output_valid, output_off;
    assign #2 held = addr;
    assign #10 sampled = addr;
    assign #10 chip = !ce_n;
    assign #3 chip_on = !ce_n;
    assign #4 chip_off = !ce_n;
    assign #4.5 output_valid = !oe_n && we_n;
    assign #4 output_off = !oe_n && we_n;

    for (genvar i=0; i<2; i++) begin : lane
        bit [7:0] mem [0:262143];
        // An unknown WE at power-up settling to inactive isn't a write.
        wire writing = {ce_n, we_n, mask_n[i]} === 3'b000;
        realtime selected, data_changed;
        always @(dq[8*i+:8]) data_changed = $realtime;
        always @(negedge mask_n[i]) selected = $realtime;
        always @(negedge writing) if ($realtime > 0) begin
            if ($realtime - addr_changed < 8 || $realtime - ce_start < 8 ||
                $realtime - selected < 8 || $realtime - wr_start < (oe_n ? 8 : 10) ||
                $realtime - data_changed < 6 || !fpga_drive ||
                $isunknown(addr) || $isunknown(dq[8*i+:8]))
                $fatal(1, "%m SRAM write timing at %t, addr=%h", $realtime, addr);
            mem[addr] <= dq[8*i+:8];
        end

        // Concurrent access paths. tAA/tCE=10, tOE=4.5, tBA=6.5 ns.
        wire byte_valid, byte_off;
        assign #6.5 byte_valid = !mask_n[i];
        assign #3 byte_off = !mask_n[i];
        wire drive = (ce_n ? chip_off : chip_on) && (!oe_n && we_n || output_off) &&
                     (!mask_n[i] || byte_off);
        // The pins can still drive during disable, but the last value is
        // no longer guaranteed once a select goes inactive.
        wire valid = !ce_n && !oe_n && we_n && !mask_n[i] &&
                     chip && output_valid && byte_valid && held == sampled;
        assign dq[8*i+:8] = drive ? (valid ? mem[sampled] : 8'hxx) : 8'hzz;
        always @(posedge drive or posedge fpga_drive)
            if (drive && fpga_drive) $fatal(1, "%m SRAM contention at %t", $realtime);
    end

    task automatic preload(input [17:0] address, input [15:0] data);
        lane[0].mem[address] = data[7:0];
        lane[1].mem[address] = data[15:8];
    endtask
endmodule

// Pin delays for the adapter tests, in ns. Exercise both turnarounds in
// one run. DQ starts driving early and releases late, OE can enable the
// chip immediately and the chip can keep driving for 4 ns after OE rises.
module gamebub_sram_pins #(
    parameter real OUT_NS, OE_NS, IN_NS, DATA_NS=OUT_NS
) (
    input wire [17:0] sram_address,
    input wire sram_ceN, sram_oeN, sram_weN, sram_dataDir,
    input wire [1:0] sram_writeMaskN,
    input wire [15:0] sram_dataOut,
    output wire [15:0] sram_dataIn
);
    localparam real BOARD = 0.5;
    wire [17:0] #(OUT_NS + BOARD) addr = sram_address;
    wire [15:0] #(DATA_NS + BOARD) data = sram_dataOut;
    wire #(2.0, OUT_NS + BOARD) drive = sram_dataDir;
    wire #(2.0, OUT_NS + BOARD) we_n = sram_weN;
    wire #(OE_NS + BOARD) oe_n = sram_oeN;
    wire [15:0] dq;
    assign dq = drive ? data : 16'hzzzz;
    assign #(IN_NS + BOARD) sram_dataIn = dq;
    is61wv25616 chip (.addr, .ce_n(sram_ceN), .oe_n, .we_n,
        .mask_n(sram_writeMaskN), .dq, .fpga_drive(drive));
endmodule
