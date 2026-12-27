/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1;
reg [7:0] ly = 0, scroll_data = 0, gfx_data = 0;
reg manual_half = 0;
wire half_xor;
reg invert_y = 0, invert_msb = 0, map_we = 0, ram_we = 0;
reg color_cen = 0;
reg index_cen = 0, code_cen = 0, byte_cen = 0, attr_cen = 0, pxl_cen = 0;
reg [7:0] index_byte = 0;
wire low_d3, low_d6, high_d3;
reg low_cen = 0, map_high_we = 0;
reg [1:0] tile_bank = 0;
reg [8:0] scan_x = 0;
reg x_low_we = 0, x_high_we = 0, x_cen = 1;
wire [2:0] phase_x;
wire reverse_x;
wire [13:0] index_word, desc_word;
wire [16:0] gfx_addr;
reg tile_flip_y = 0, tile_flip_x = 0;
reg [3:0] color_d = 0;
wire [7:0] tile_data = {tile_bank, tile_flip_y, tile_flip_x, color_d};
wire [7:0] tile_code;
wire [1:0] map_group, gfx_bank;
wire [2:0] gfx_x;
wire [2:0] desc_hi;
wire [7:0] desc_lo;
wire [2:0] desc_row, ram_row;
wire [3:0] gfx_y;
wire [7:0] map_addr, pal_addr;
integer rows = 0, pens = 0;

jtargus_map uut(.*);

`ifdef ARGUS_GATE_TEST
reg stream = 0, reverse_scan = 0;
reg block_reverse, tile_reverse;
assign half_xor = stream ? !tile_reverse : manual_half;
always @(posedge clk) begin
    if (rst) begin
        block_reverse <= 0;
        tile_reverse <= 0;
    end else begin
        if (index_cen) block_reverse <= index_byte[6];
        if (code_cen) tile_reverse <= tile_data[4] != block_reverse;
    end
end
wire [5:0] phase_d, phase_q;
wire phase_index, phase_tile, phase_pair, ic52_q, ref_reverse;
reg [8:0] raster_x;
wire [13:0] ref_index_word, ref_desc_word;
wire [14:0] ref_pattern_addr;
wire ref_low_d3, ref_low_d6, ref_high_d3;
wire [7:0] ref_tile_code;
wire [7:0] ref_gfx_a14_a7;
wire [1:0] ref_map_group, ref_gfx_bank;
wire [2:0] ref_gfx_x;
wire [2:0] ref_desc_hi;
wire [7:0] ref_desc_lo;
wire [2:0] ref_desc_row, ref_ram_row;
wire [3:0] ref_gfx_y;
wire [7:0] ref_pal_addr;
`include "map.vh"
localparam integer STEP = 1;
`else
assign half_xor = manual_half;
localparam integer STEP = 17;
`endif

task automatic rise;
    reg [7:0] before_edge;
    #99;
    before_edge = map_addr;
    #1 clk = 1;
    #100;
    if (!rst && pxl_cen && before_edge !== pal_addr) $fatal(1, "FAIL IC69 capture");
`ifdef ARGUS_GATE_TEST
    if (!rst && {index_word, desc_word, gfx_addr} !==
                {ref_index_word, ref_desc_word, ref_gfx_bank, ref_pattern_addr})
        $fatal(1, "FAIL ROM addresses at %t: %h/%h %h/%h %h/%h", $time, index_word,
               ref_index_word, desc_word, ref_desc_word, gfx_addr, {ref_gfx_bank, ref_pattern_addr});
    if (!rst && ref_gfx_a14_a7 !== tile_code)
        $fatal(1, "FAIL graphics address A14..A7 for code %h at time %t", tile_code, $time);
    if (!rst && {low_d3, low_d6, high_d3, map_group, desc_hi, desc_lo, desc_row, gfx_y, gfx_x, ram_row, gfx_bank, tile_code, pal_addr} !==
                {ref_low_d3, ref_low_d6, ref_high_d3, ref_map_group, ref_desc_hi, ref_desc_lo, ref_desc_row, ref_gfx_y, ref_gfx_x, ref_ram_row, ref_gfx_bank, ref_tile_code, ref_pal_addr})
        $fatal(1, "FAIL gate mismatch at row %0d, pen %0d, time %t", rows, pens, $time);
`endif
endtask

task automatic fall;
    clk = 0;
    #1;
endtask

task automatic tick;
    rise();
    fall();
endtask

task automatic check_index;
    reg [7:0] previous;
    previous = desc_lo;
    for (int i = 0; i < 65536; i++) begin
        low_cen = 1;
        index_byte = i[7:0];
        tick();
        low_cen = 0;
        if ({low_d6, low_d3} !== {i[6], i[3]}) $fatal(1, "FAIL IC9 capture %h", i);
        if (desc_lo !== previous) $fatal(1, "FAIL early index %h", i);
        index_cen = 1;
        index_byte = i[15:8];
        tick();
        index_cen = 0;
        if ({low_d6, low_d3, high_d3, desc_hi, desc_lo, desc_row} !== {i[6], i[3], i[11:8], i[7:0], {3{i[15]}}})
            $fatal(1, "FAIL index %h", i);
        previous = i[7:0];
    end
    $display("PASS Argus map: 65536 index pairs");
endtask

task automatic check_code;
    reg [7:0] previous;
    previous = tile_code;
    for (int i = 0; i < 65536; i++) begin
        {tile_bank, tile_flip_y, tile_flip_x, color_d} = i[7:0];
        color_cen = 1;
        tick();
        if (tile_code !== previous) $fatal(1, "FAIL early code %h", i);
        {tile_bank, tile_flip_y, tile_flip_x, color_d} = i[15:8];
        code_cen = 1;
        tick();
        code_cen = 0;
        color_cen = 0;
        if ({gfx_bank, tile_code} !== {i[15:14], i[7:0]}) $fatal(1, "FAIL code or bank %h", i);
        {tile_bank, tile_flip_y, tile_flip_x, color_d} = ~i[15:8];
        tick();
        if ({gfx_bank, tile_code} !== {i[15:14], i[7:0]}) $fatal(1, "FAIL code hold %h", i);
        code_cen = 1;
        tick();
        code_cen = 0;
        if (tile_code !== i[15:8]) $fatal(1, "FAIL second capture %h", i);
        previous = i[15:8];
    end
    $display("PASS Argus map: 65536 code and attribute pairs");
endtask

task automatic write_high(input bit high);
    scroll_data = {{7{!high}}, high};
    map_high_we = 1;
    tick();
    map_high_we = 0;
endtask

task automatic check_scroll_write;
    scroll_data = 8'ha5;
    map_we = 1;
    tick();
    map_we = 0;
    for (int i = 0; i < 3; i++) begin
        scroll_data = {{7{!i[0]}}, i[0]};
        map_high_we = 1;
        rise();
        if ({map_group, desc_row, gfx_y} !== {i[0], 8'ha5})
            $fatal(1, "FAIL high scroll write %0d", i);
        fall();
        map_high_we = 0;
    end
    scroll_data = 0;
    map_we = 1;
    tick();
    map_we = 0;
endtask

task automatic write_x(input reg [15:0] offset);
    scroll_data = offset[7:0];
    x_low_we = 1;
    tick();
    x_low_we = 0;
    scroll_data = offset[15:8];
    x_high_we = 1;
    tick();
    x_high_we = 0;
endtask

task automatic check_columns;
    reg [15:0] expected;
    int distance;
    expected = 0;
    for (int i = 0; i < 65536; i += STEP) begin
        x_cen = 0;
        write_x(i[15:0]);
        if (index_word !== {expected[15:4], 2'b00})
            $fatal(1, "FAIL horizontal hold at offset %h", i);
        x_cen = 1;
        for (int j = 0; j < 2; j++) begin
            scan_x = 9'(i * 197 + 31);
            scan_x[6] = j[0];
            distance = int'(scan_x);
            if (distance >= 448 || (distance >= 320 && distance < 384)) distance -= 512;
            expected = 16'(i + distance);
            tick();
            if ({index_word, gfx_x} !== {expected[15:4], 2'b00, expected[3:1]})
                $fatal(1, "FAIL column at offset %h distance %0d", i, distance);
        end
    end
    scan_x = 0;
    write_x(0);
    tick();
    $display("PASS Argus map: horizontal offsets, extension and register hold, step %0d", STEP);
endtask

task automatic check_horizontal;
    reg [2:0] expected;
    for (int i = 0; i < 128; i++) begin
        index_byte[6] = i[4];
        index_byte[3] = i[6];
        index_cen = 1;
        tick();
        index_byte[6] = !i[4];
        index_byte[3] = !i[6];
        tile_flip_x = i[5];
        code_cen = 1;
        tick();
        index_cen = 0;
        code_cen = 0;
        tile_flip_x = !i[5];
        manual_half = i[3];
        scan_x[3:1] = i[2:0];
        tick();
        expected[1:0] = i[5] != i[4] ? 2'd3-i[1:0] : i[1:0];
        expected[2] = i[3] ? !i[2] : i[2];
        if (gfx_x !== expected) $fatal(1, "FAIL horizontal inversion %h", i);
        manual_half = !manual_half;
        #10;
        if (gfx_x !== (expected ^ 3'b100)) $fatal(1, "FAIL A6 control %h", i);
        tile_flip_x = i[5];
        code_cen = 1;
        tick();
        code_cen = 0;
        if (gfx_x !== ~expected) $fatal(1, "FAIL delayed D6 %h", i);
    end
    index_byte[6] = 0;
    manual_half = 0;
    index_cen = 1;
    tick();
    index_cen = 0;
    code_cen = 1;
    tick();
    code_cen = 0;
    $display("PASS Argus map: 128 horizontal combinations, delayed D6 and independent A6");
endtask

task automatic check_rows;
    reg [8:0] first;
    reg [7:0] second, base;
    for (int mode = 0; mode < 32; mode++) begin
        {invert_msb, invert_y, index_byte[7], tile_flip_y} = mode[3:0];
        write_high(mode[4]);
        tile_bank = mode[3:2];
        tile_flip_x = mode[1];
        index_byte[2:0] = mode[3:1];
        index_cen = 1;
        tick();
        index_cen = 0;
        code_cen = 1;
        tick();
        code_cen = 0;
        for (int offset = 0; offset < 256; offset += STEP) begin
            scroll_data = offset[7:0];
            map_we = 1;
            tick();
            map_we = 0;
            scroll_data = ~offset[7:0];
            ram_we = 1;
            tick();
            ram_we = 0;
            for (int y = 0; y < 256; y++) begin
                ly = y[7:0];
                scan_x[3:1] = y[2:0];
                manual_half = tile_flip_x;
                tick();
                base = {invert_msb ? !ly[7] : ly[7], invert_y ? 7'd127-ly[6:0] : ly[6:0]};
                first = {1'b0, base} + {1'b0, offset[7:0]} + {mode[4], 8'b0};
                second = base - offset[7:0] - 8'd1;
                if (desc_hi !== index_byte[2:0] || map_group !== first[8:7] || gfx_bank !== tile_bank || ram_row !== second[6:4] ||
                    desc_row !== (index_byte[7] ? 3'd7-first[6:4] : first[6:4]) ||
                    gfx_y !== (index_byte[7] != tile_flip_y ? 4'd15-first[3:0] : first[3:0]) ||
                    gfx_x !== (tile_flip_x ? 3'd7-y[2:0] : y[2:0]))
                    $fatal(1, "FAIL row %0d offset %0d mode %0d", y, offset, mode);
                rows++;
            end
        end
    end
endtask

task automatic check_pixels;
    for (int i = 0; i < 256; i++) begin
        for (int j = 0; j < 64; j++) begin
            gfx_data = i[7:0];
            index_byte[6] = j[5];
            index_cen = 1;
            tick();
            index_byte[6] = j[5] ^ j[0];
            {tile_flip_x, color_d} = j[4:0];
            color_cen = 1;
            code_cen = 1;
            tick();
            color_cen = 0;
            index_cen = 0;
            tile_flip_x = !tile_flip_x;
            color_d = ~color_d;
            byte_cen = 1;
            attr_cen = 1;
            tick();
            byte_cen = 0;
            attr_cen = 0;
            gfx_data = ~gfx_data;
            code_cen = 0;
            for (int k = 0; k < 2; k++) begin
                scan_x[0] = k[0];
                pxl_cen = 0;
                tick();
                pxl_cen = 1;
                tick();
                if (pal_addr !== {j[3:0], k[0] == (j[4] ^ j[5]) ? i[7:4] : i[3:0]})
                    $fatal(1, "FAIL byte %h attribute %h phase %d", i, j, k);
                pens++;
            end
            pxl_cen = 0;
        end
    end
endtask

`ifdef ARGUS_GATE_TEST
reg [7:0] index_rom[0:32767], tile_rom[0:32767], gfx_rom[0:131071];

reg [7:0] expected_line[0:65535];

task automatic stream_window(input reg [15:0] base, input bit backwards, input reg [7:0] row);
    reg [15:0] position;
    reg [2:0] phase, previous;
    reg [5:0] edges, decoded, held;
    reverse_scan = backwards;
    invert_msb = backwards;
    invert_y = backwards;
    ly = row ^ {8{backwards}};
    x_cen = 0;
    write_x(backwards ? -16'd304 - base : base + 16'd48);
    raster_x = 127;
    scan_x = {1'b1, 8'd127 ^ {8{backwards}}};
    x_cen = 1;
    tick();
    stream = 1;
    held = 0;
    pxl_cen = 1;
    for (int h = 128; h < 475; h++) begin
        phase = h[2:0] + base[2:0];
        raster_x = h[8:0];
        scan_x = {~h[8], (h[8] ? h[7] : h[6]) ^ backwards, h[6:0] ^ {7{backwards}}};
        previous = phase - 3'd1;
        #1;
        if ({phase_pair, ic52_q, phase_index, phase_tile, ref_reverse, reverse_x, phase_x} !==
            {previous[0], ~previous[0], previous[1], previous[1], tile_reverse, tile_reverse, previous ^ {3{backwards}}})
            $fatal(1, "FAIL ROM phase or reversal at %d", phase);
        index_byte = index_rom[{index_word, previous[1]}];
        {tile_bank, tile_flip_y, tile_flip_x, color_d} = tile_rom[{desc_word, previous[1]}];
        gfx_data = gfx_rom[gfx_addr];
        case (previous)
            0: decoded = 6'b100111;
            2: decoded = 6'b101110;
            4: decoded = 6'b011011;
            6: decoded = 6'b011101;
            default: decoded = 6'b111111;
        endcase
        edges = decoded & ~held;
        if ({phase_d, phase_q} !== {decoded, held})
            $fatal(1, "FAIL decoder phase %d inputs %b outputs %b", phase, phase_d, phase_q);
        if (h > 128 && edges[2] !== (phase == 6)) $fatal(1, "FAIL IC48 Q2");
        held = decoded;
        {color_cen, low_cen, attr_cen, code_cen, index_cen} = {edges[5:3], edges[1:0]};
        byte_cen = !phase[0];
        tick();
        if (h >= 219) begin
            position = base + 16'(h - 219);
            if (backwards) position = ~position;
            if (pal_addr !== expected_line[position])
                $fatal(1, "FAIL stream row %d X %h reverse %b: %h expected %h",
                       ly, position, backwards, pal_addr, expected_line[position]);
        end
    end
    stream = 0;
    {pxl_cen, byte_cen, color_cen, low_cen, attr_cen, code_cen, index_cen} = 0;
endtask

task automatic check_stream(input string file);
    int fd, lines;
    fd = $fopen({file, ".pixels"}, "rb");
    if (fd == 0) $fatal(1, "FAIL opening map lines");
    lines = 0;
    for (int y = 0; y < 512; y++) begin
        if (!$test$plusargs("full") && y % 128 != 0 && y % 128 != 127) continue;
        if ($fseek(fd, y * 65536, 0) != 0 || $fread(expected_line, fd) != 65536)
            $fatal(1, "FAIL map line %0d", y);
        write_high(y[8]);
        for (int page = 0; page < 256; page++) begin
            stream_window({page[7:0], 8'(y * 73 + y / 128)}, 0, y[7:0]);
            stream_window({page[7:0], 8'(y * 73 + y / 128)}, 1, y[7:0]);
        end
        lines++;
    end
    $fclose(fd);
    if (lines != ($test$plusargs("full") ? 512 : 8)) $fatal(1, "FAIL coverage %0d", lines);
    $display("PASS Argus map: %0d streamed pixels per direction across %0d rows", lines * 65536, lines);
endtask

task automatic check_rom;
    string file;
    int fd, count, early_color_errors;
    reg [8:0] scan;
    reg [7:0] lo, hi, code, flags, data, expected;
    reg [15:0] x;
    if ($value$plusargs("vectors=%s", file)) begin
        $readmemh({file, ".index"}, index_rom);
        $readmemh({file, ".tiles"}, tile_rom);
        $readmemh({file, ".gfx"}, gfx_rom);
        fd = $fopen(file, "r");
        if (fd == 0) $fatal(1, "FAIL opening map vectors");
        count = 0;
        early_color_errors = 0;
        invert_y = 0;
        invert_msb = 0;
        scroll_data = 0;
        map_we = 1;
        tick();
        map_we = 0;
        while ($fscanf(fd, "%h %h %h %h %h %h %h %h", scan, x, lo, hi, code, flags, data, expected) == 8) begin
            ly = scan[7:0];
            write_high(scan[8]);
            x_cen = 0;
            write_x({x[15:8], 8'h00});
            scan_x = {1'b0, x[7:0]};
            x_cen = 1;
            tick();
            if (index_word !== {x[15:4], scan[8:7]}) $fatal(1, "FAIL index address %0d", count);
            index_byte = index_rom[{index_word, 1'b0}];
            if (index_byte !== lo) $fatal(1, "FAIL index low byte %0d", count);
            low_cen = 1;
            tick();
            low_cen = 0;
            index_byte = index_rom[{index_word, 1'b1}];
            if (index_byte !== hi) $fatal(1, "FAIL index high byte %0d", count);
            index_cen = 1;
            tick();
            index_cen = 0;
            if ({low_d6, low_d3, high_d3, map_group, desc_hi, desc_lo, desc_row} !==
                {lo[6], lo[3], hi[3], scan[8:7], hi[2:0], lo, hi[7] ? ~scan[6:4] : scan[6:4]})
                $fatal(1, "FAIL ROM15 vector %0d", count);
            {tile_bank, tile_flip_y, tile_flip_x, color_d} = tile_rom[{desc_word, 1'b0}];
            if ({tile_bank, tile_flip_y, tile_flip_x, color_d} !== code) $fatal(1, "FAIL code byte %0d", count);
            color_cen = 1;
            tick();
            color_cen = 0;
            {tile_bank, tile_flip_y, tile_flip_x, color_d} = tile_rom[{desc_word, 1'b1}];
            if ({tile_bank, tile_flip_y, tile_flip_x, color_d} !== flags) $fatal(1, "FAIL attribute byte %0d", count);
            manual_half = tile_flip_x;
            {code_cen, color_cen, attr_cen} = 3'b111;
            tick();
            {code_cen, color_cen, attr_cen} = 0;
            pxl_cen = 1;
            tick();
            pxl_cen = 0;
            if (pal_addr[7:4] !== code[3:0]) $fatal(1, "FAIL early palette capture %0d", count);
            if (count >= 26624 && pal_addr[7:4] !== expected[7:4]) early_color_errors++;
            gfx_data = gfx_rom[gfx_addr];
            if (gfx_data !== data) $fatal(1, "FAIL pattern data %0d", count);
            {attr_cen, byte_cen} = 2'b11;
            tick();
            {attr_cen, byte_cen} = 0;
            if (tile_code !== code || gfx_bank !== flags[7:6] ||
                gfx_y !== (flags[5] != hi[7] ? ~scan[3:0] : scan[3:0]) ||
                gfx_x !== (flags[4] ? ~x[3:1] : x[3:1]))
                $fatal(1, "FAIL pattern vector %0d", count);
            pxl_cen = 1;
            tick();
            pxl_cen = 0;
            if (pal_addr !== expected)
                $fatal(1, "FAIL palette at vector %0d: %h expected %h", count, pal_addr, expected);
            count++;
        end
        $fclose(fd);
        if (count != 26624 + 131072) $fatal(1, "FAIL vector count %0d", count);
        if (early_color_errors != 128370) $fatal(1, "FAIL early palette control %0d", early_color_errors);
        $display("PASS Argus map: ROM addresses through palette, 26624 D7 pixels and 131072 descriptor samples");
        check_stream(file);
    end
endtask
`endif

initial begin
    if ($test$plusargs("dump")) begin
        $dumpfile("test.lxt");
        $dumpvars;
    end
    {map_high_we, map_we, ram_we, low_cen, index_cen, code_cen, color_cen, attr_cen, byte_cen, pxl_cen} = 10'h3ff;
    x_low_we = 1;
    x_high_we = 1;
    repeat (3) tick();
    x_low_we = 0;
    x_high_we = 0;
    {map_high_we, map_we, ram_we, low_cen, index_cen, code_cen, color_cen, attr_cen, byte_cen, pxl_cen} = 0;
    if ({low_d3, low_d6, high_d3, map_group, desc_hi, desc_lo, desc_row, gfx_y, gfx_x, ram_row, gfx_bank, tile_code, pal_addr} !== 0)
        $fatal(1, "FAIL reset");
    rst = 0;
    check_scroll_write();
    check_columns();
    check_index();
    check_code();
    index_byte = 0;
    index_cen = 1;
    tick();
    index_byte[7] = 1;
    code_cen = 1;
    tick();
    if (desc_row !== 7 || gfx_y !== 0) $fatal(1, "FAIL simultaneous capture");
    index_byte[7] = 0;
    tick();
    if (desc_row !== 0 || gfx_y !== 15) $fatal(1, "FAIL delayed inversion");
    code_cen = 0;
    index_cen = 0;
    check_horizontal();
    check_rows();
    check_pixels();
`ifdef ARGUS_GATE_TEST
    check_rom();
    for (int i = 0; i < 1024; i++) begin
        {x_low_we, x_high_we, x_cen, color_d, gfx_data} = 15'($urandom);
        {low_cen, index_cen, code_cen, byte_cen, color_cen, attr_cen, pxl_cen} = i[6:0];
        {tile_bank, tile_flip_x, tile_flip_y, index_byte, scan_x, ly} = 29'($urandom);
        {manual_half, map_high_we, map_we, ram_we, scroll_data} = 12'($urandom);
        tick();
    end
    $display("PASS Argus map: 1024 overlapping strobes");
`endif
    $display("PASS Argus map: %0d rows, %0d pixel cases", rows, pens);
    $finish;
end

endmodule
