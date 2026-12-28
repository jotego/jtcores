/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

localparam [4:0] RAM   = 5'b10000,
                 LOAD  = 5'b01000,
                 COLOR = 5'b00100,
                 BYTE  = 5'b00010,
                 EN    = 5'b00001;

reg clk = 0, rst = 1;
reg ram_cen = 0, load_cen = 0, color_cen = 0, byte_cen = 0, enable_cen = 0;
reg [7:0] ram_data = 0, rom_data = 0;
reg [3:0] scan_x = 0, scan_y = 0;
reg enable_data = 0;
wire [14:0] rom_addr;
wire [7:0] tile_addr;
wire tile_valid;

reg [7:0] pattern [0:32767];
reg [32767:0] seen_addr = 0;
reg [15:0] seen_pen = 0;
integer samples = 0;
string rom_file;

jtargus_bg1 uut(.*);

`ifdef ARGUS_GATE_TEST
reg access_mode = 0, map_clk = 0, map_pol = 0, tile_sel_n = 1, wr_n = 1;
`include "bg1.vh"

task automatic check_access;
    integer mode, start, step;
    reg [2:0] xp;
    reg granted;
    begin
        access_mode = 1;
        for (mode = 0; mode < 4; mode = mode + 1) begin
            {map_pol, wr_n} = mode[1:0];
            for (start = 0; start < 8; start = start + 1) begin
                granted = 0;
                for (step = -1; step <= 8; step = step + 1) begin
                    xp = start[2:0] + step[2:0];
                    scan_x = {1'b0, xp};
                    tile_sel_n = step < 0 || step == 8;
                    #80;
                    if (gate_oe_n !== !(granted && !tile_sel_n))
                        $fatal(1, "FAIL BG1 enable before clock at %d", step);
                    map_clk = 1;
                    #100;
                    if (tile_sel_n) granted = 0;
                    else if (xp == {3{map_pol}}) granted = 1;
                    if (gate_oe_n !== !granted || gate_we_n !== (wr_n || !granted))
                        $fatal(1, "FAIL BG1 RAM mode=%d start=%d step=%d", mode, start, step);
                    if (gate_hold !== (!tile_sel_n && !granted))
                        $fatal(1, "FAIL BG1 clock hold mode=%d start=%d step=%d", mode, start, step);
                    map_clk = 0;
                    #40;
                end
            end
        end
        access_mode = 0;
        scan_x = 0;
        $display("PASS BG1 arbitration, 8 request phases, both polarities, read and write");
    end
endtask
`endif

task automatic phase(input [4:0] enables);
    begin
        {ram_cen, load_cen, color_cen, byte_cen, enable_cen} = enables;
        #60;
        clk = 1;
        #60;
        clk = 0;
        #60;
`ifdef ARGUS_GATE_TEST
        if (!rst) begin
            if (gate_rom_addr !== rom_addr || gate_tile_valid !== tile_valid)
                $fatal(1, "FAIL gate address/enable at %t: gate %h %b RTL %h %b",
                    $time, gate_rom_addr, gate_tile_valid, rom_addr, tile_valid);
            if (gate_tile_addr[7:4] !== tile_addr[7:4] ||
                gate_tile_addr[3:0] !== (tile_valid ? tile_addr[3:0] : 4'bzzzz))
                $fatal(1, "FAIL IC82 D at %t: gate %h RTL %h valid %b",
                    $time, gate_tile_addr, tile_addr, tile_valid);
        end
`endif
    end
endtask

task automatic check_pixel(input [7:0] expected);
    if (tile_addr !== expected)
        $fatal(1, "FAIL tile %h expected %h at ROM %h x %d y %d",
            tile_addr, expected, rom_addr, scan_x, scan_y);
endtask

task automatic check_pipeline;
    begin
        enable_data = 1;
        phase(EN);
        if (!tile_valid) $fatal(1, "FAIL enable capture");
        enable_data = 0;

        ram_data = 8'h25;
        phase(RAM);
        ram_data = 8'h1c;
        rom_data = 8'h7a;
        phase(RAM | LOAD | COLOR | BYTE);
        if (rom_addr !== {8'h25, 7'h03}) $fatal(1, "FAIL shared edge address %h", rom_addr);
        check_pixel(8'h57);
        if (!tile_valid) $fatal(1, "FAIL enable hold");

        phase(COLOR);
        check_pixel(8'hca);
        if (rom_addr !== {8'h25, 7'h03}) $fatal(1, "FAIL address changed at palette edge");

        rom_data = 8'hb6;
        scan_x = 1;
        phase(EN);
        if (tile_valid) $fatal(1, "FAIL disable capture");
        check_pixel(8'hc7);

        enable_data = 1;
        phase(0);
        if (tile_valid) $fatal(1, "FAIL disable hold");
        phase(EN);
        check_pixel(8'hc7);
        if (!tile_valid) $fatal(1, "FAIL re-enable");
    end
endtask

task automatic sweep;
    reg [3:0] x, y, color, pen;
    reg [14:0] address;
    reg [7:0] data;
    begin
        for (integer id = 0; id < 256; id++) begin
            for (integer flip = 0; flip < 4; flip++) begin
                color = id[3:0] ^ id[7:4] ^ {2'b0, flip[1:0]};
                ram_data = id[7:0];
                phase(RAM);
                ram_data = {2'b01, flip[1:0], color};
                phase(RAM | LOAD);
                ram_data = ~ram_data;
                phase(COLOR);
                for (integer v = 0; v < 16; v++) begin
                    scan_y = v[3:0];
                    y = flip[1] ? 4'd15 - scan_y : scan_y;
                    for (integer u = 0; u < 16; u++) begin
                        scan_x = u[3:0];
                        x = flip[0] ? 4'd15 - scan_x : scan_x;
                        address = {id[7:0], x[3], y, x[2:1]} ^ 15'h0040;
                        #10;
                        if (rom_addr !== address) $fatal(1, "FAIL before byte capture %h expected %h", rom_addr, address);
`ifdef ARGUS_GATE_TEST
                        if (gate_rom_addr !== address) $fatal(1, "FAIL gate before byte capture %h expected %h", gate_rom_addr, address);
`endif
                        if (!u[0]) begin
                            if (rom_file != "") data = pattern[address];
                            else data = address[7:0] ^ {address[14:8], address[5]};
                            rom_data = data;
                            phase(BYTE);
                            rom_data = ~data;
                        end else phase(0);
                        if (rom_addr !== address)
                            $fatal(1, "FAIL IC99 address %h expected %h at x %d y %d", rom_addr, address, scan_x, scan_y);
                        pen = x[0] ? data[3:0] : data[7:4];
                        check_pixel({color, pen});
                        seen_addr[address] = 1;
                        seen_pen[pen] = 1;
                        samples++;
                    end
                end
            end
        end
    end
endtask

initial begin
`ifndef ARGUS_GATE_TEST
    $dumpfile("test.lxt");
    $dumpvars(0, clk, rom_addr, tile_addr, tile_valid);
    $dumpon;
`endif
`ifdef ARGUS_GATE_TEST
    check_access();
`endif
    if ($value$plusargs("rom=%s", rom_file)) $readmemh(rom_file, pattern);
    phase(RAM | LOAD | COLOR | BYTE | EN);
    if (rom_addr !== 15'h0040 || tile_addr !== 0 || tile_valid !== 0)
        $fatal(1, "FAIL FPGA reset");
    rst = 0;
    phase(RAM | LOAD | COLOR | BYTE | EN);
    check_pipeline();
    sweep();
    if (~&seen_addr || ~&seen_pen || samples != 262144) $fatal(1, "FAIL coverage");
    $display("PASS %0d BG1 pixels, 32768 pattern addresses, 16 pens", samples);
    $finish;
end

endmodule
