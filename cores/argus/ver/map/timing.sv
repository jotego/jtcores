/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`ifdef ARGUS_MAP_TIMING
`timescale 1ns/1ps

module timing;

reg [7:0] index_rom[0:32767], tile_rom[0:32767], gfx_rom[0:131071], line[0:65535];
reg [7:0] scroll_data, ly;
reg [8:0] scan_x;
reg reverse_scan, clk = 0, stream = 0;
reg x_low_we = 0, x_high_we = 0, map_we = 0, map_high_we = 0;
reg x_cen = 0, pxl_cen = 0;
reg [8:0] raster_x;
wire ram_we = 0, invert_y = reverse_scan, invert_msb = reverse_scan, half_xor = 0;
wire index_cen = 0, low_cen = 0, code_cen = 0, attr_cen = 0, color_cen = 0;
wire [5:0] phase_d, phase_q;
wire phase_index, phase_tile, phase_pair, ic52_q, ref_reverse;

wire [13:0] ref_index_word, ref_desc_word;
wire [14:0] ref_pattern_addr;
wire ref_low_d3, ref_low_d6, ref_high_d3;
wire [7:0] ref_tile_code, ref_gfx_a14_a7;
wire [1:0] ref_map_group, ref_gfx_bank;
wire [2:0] ref_gfx_x, ref_desc_hi, ref_desc_row, ref_ram_row;
wire [7:0] ref_desc_lo, ref_pal_addr;
wire [3:0] ref_gfx_y;

bit direct, delayed, force_d6, tile_only;
wire tile_flip;
int hold_ns, unknown;
int access_ns;
wire #10 delayed_inv = ic52_q;
wire #10 delayed_phase = phase_pair;
wire pair_clock = direct ? (delayed ? delayed_phase : phase_pair) : (delayed ? delayed_inv : ic52_q);
wire [7:0] index_byte, tile_data, gfx_data;
assign #(access_ns) index_byte = index_rom[{ref_index_word, phase_index}] | (force_d6 && phase_index ? 8'h40 : 8'h00);
assign #(access_ns) tile_data = tile_rom[{ref_desc_word, phase_tile}];
wire [16:0] gfx_pins = {ref_gfx_bank, ref_pattern_addr};
wire [16:0] #(hold_ns) leaving = gfx_pins;
wire [16:0] #(access_ns) settled = gfx_pins;
assign gfx_data = hold_ns != 0 && leaving != settled ? 8'hxx : gfx_rom[settled];

`include "map.vh"

int pixels, errors;
task automatic tick;
    #83.333 clk = 1;
    #83.334 clk = 0;
endtask

task automatic window(input reg [15:0] base, input bit reverse, input reg [8:0] row);
    reg [15:0] x;
    reverse_scan = reverse;
    ly = row[7:0] ^ {8{reverse}};
    x_cen = 0;
    pxl_cen = 0;
    stream = 0;
    scroll_data = 0;
    map_we = 1;
    tick();
    map_we = 0;
    scroll_data = {7'd0, row[8]};
    map_high_we = 1;
    tick();
    map_high_we = 0;
    scroll_data = base[7:0];
    x_low_we = 1;
    tick();
    x_low_we = 0;
    scroll_data = base[15:8];
    x_high_we = 1;
    tick();
    x_high_we = 0;
    x_cen = 1;
    pxl_cen = 1;
    stream = 1;
    raster_x = 128;
    scan_x = 0;
    #63.333;
    for (int h = 128; h < 480; h++) begin
        #83.333 clk = 1;
        #20;
        raster_x = h[8:0] + 9'd1;
        #63.334 clk = 0;
        x = base + (reverse ? 16'd511 - h[15:0] : h[15:0] - 16'd256);
        if (h < 192) x = reverse ? x - 16'd384 : x + 16'd384;
        if (ref_index_word !== {x[15:4], row[8:7]})
            $fatal(1, "FAIL ROM15 address H=%h X=%h Y=%h got %h", h, x, row, ref_index_word);
        if (h >= 224) begin
            x = h[15:0] - 16'd11;
            x = base + (reverse ? 16'd511 - x : x - 16'd256);
            if (force_d6) x = x ^ 16'h000f;
            if (tile_only && force_d6 && ref_pal_addr !== line[x ^ 16'h0008])
                $fatal(1, "FAIL D6 half selection X=%h Y=%h", x, row);
            if ($isunknown(ref_pal_addr)) unknown++;
            if (ref_pal_addr !== line[x]) begin
                if (!direct && access_ns <= 250 && hold_ns != 9 && !(tile_only && force_d6))
                    $fatal(1, "FAIL ROM %0d ns X=%h Y=%h got %h want %h", access_ns, x, row, ref_pal_addr, line[x]);
                errors++;
            end
            pixels++;
        end
    end
endtask

int fd;
task automatic trial(input bit raw_phase, add_delay, input int read_ns, valid_ns);
    direct = raw_phase;
    delayed = add_delay;
    access_ns = read_ns;
    hold_ns = valid_ns;
    unknown = 0;
    errors = 0;
    pixels = 0;
    for (int i = 0; i < 8; i++) begin
        int y;
        y = (i / 2) * 128 + (i % 2) * 127;
        if ($fseek(fd, y * 65536, 0) != 0 || $fread(line, fd) != 65536)
            $fatal(1, "FAIL map row %0d", y);
        for (int j = 0; j < 4; j++) begin
            reg [15:0] base;
            case (j)
                0: base = 16'h17e0;
                1: base = 16'h4c80;
                2: base = 16'h6c60;
                3: base = 16'hff00;
            endcase
            window(base + i[15:0] + 16'd192, 0, y[8:0]);
            window(base + i[15:0] + 16'd106, 1, y[8:0]);
        end
    end
    if (pixels != 16384) $fatal(1, "FAIL row coverage");
    if ((direct || access_ns >= 300) && errors == 0) $fatal(1, "FAIL negative timing control");
    if (hold_ns == 9 && unknown == 0) $fatal(1, "FAIL short hold did not expose an uncertain sample");
    if (access_ns <= 250 && hold_ns == 0 && unknown != 0) $fatal(1, "FAIL unknown data");
    $display("IC33 %s +%0d ns ROM %0d ns hold test %0d ns, %0d/%0d mismatches, %0d unknown",
             direct ? "direct" : "inverted", delayed ? 10 : 0, access_ns, hold_ns, errors, pixels, unknown);
endtask

initial begin
    string file;
    if (!$value$plusargs("vectors=%s", file)) $fatal(1, "FAIL missing ROMs");
    $readmemh({file, ".index"}, index_rom);
    $readmemh({file, ".tiles"}, tile_rom);
    $readmemh({file, ".gfx"}, gfx_rom);
    fd = $fopen({file, ".pixels"}, "rb");
    if (fd == 0) $fatal(1, "FAIL opening map lines");
    for (int ns = 100; ns <= 350; ns += 50) begin
        trial(0, 1, ns, 0);
        trial(1, 0, ns, 0);
    end
    trial(0, 0, 150, 0);
    trial(1, 1, 150, 0);
    trial(0, 1, 150, 9);
    trial(0, 1, 150, 13);
    for (int i = 1; i < 32768; i += 2)
        if (index_rom[i][6] !== 1'b0) $fatal(1, "FAIL expected clear D6 in high byte");
    tile_only = 1;
    $display("IC5.12 from inverted tile flip, original D6");
    trial(0, 1, 150, 0);
    force_d6 = 1;
    $display("IC5.12 from inverted tile flip, synthetic high D6");
    trial(0, 1, 150, 0);
    if (errors != 7618) $fatal(1, "FAIL D6 half selection count %0d", errors);
    tile_only = 0;
    $display("IC5.12 from inverted combined flip, synthetic high D6");
    trial(0, 1, 150, 0);
    $fclose(fd);
    $display("PASS Argus map: 6 ROM access times, 2 IC33 phases, delay, hold and D6 controls");
    $finish;
end
endmodule
`endif
