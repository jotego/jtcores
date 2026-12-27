/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1;
reg code_cen = 0, attr_cen = 0, row_cen = 0, color_cen = 0, byte_cen = 0, pxl_cen = 0;
reg [7:0] ram_data = 0, rom_data = 0;
reg [2:0] scan_y = 0;
reg ds5 = 0, h0 = 0, flip_x = 0;
reg [3:0] color = 0;
reg [7:0] map_addr = 0, tile_addr = 0;
reg cpu_cs = 0, tile_valid = 1;
wire pal_valid;
reg [10:0] ba = 0;
wire [9:0] cpu_addr = ba[9:0];
reg [7:0] h = 0, v = 0;
reg ly6 = 0, wr_n = 0, inhibit = 0;
wire cpu_sel = ~h[2];
wire invert = ds5;
wire [10:0] ram_addr;
wire we_n;
wire [13:0] rom_addr;
wire [7:0] text_addr;
wire [9:0] pal_addr;
reg [9:0] video_hold;
reg       valid_hold;
reg [7:0] glyphs [0:16383];
reg [15:0] seen = 0;
integer samples = 0;

jtargus_text uut_text(.h2(h[2]), .h1(h[1]), .pal_addr(text_addr), .*);
jtargus_priority uut_priority(.*);
jtargus_txram uut_ram(.hcol(h[7:3]), .h1(h[1]), .vrow(v[5:3]), .v7(v[7]), .*);

`ifdef ARGUS_GATE_TEST
reg scan_clocks = 0;
reg addr_test = 0;
`include "text.vh"
`endif

task automatic addresses;
    reg [10:0] display_addr;
    begin
`ifdef ARGUS_GATE_TEST
        addr_test = 1;
`endif
        for (integer i = 0; i < 32768; i++) begin
            {ds5, wr_n, inhibit, ba} = {i[14], i[12:0]};
            h = {ba[10:6], ~i[13], ~ba[0], 1'b0};
            v = {ba[5], ~ba[4], ba[3:1], 3'b000};
            ly6 = ba[4];
            display_addr = ba ^ (invert ? 11'h7ff : 11'd1);
            #2;
            if (ram_addr !== (cpu_sel ? ba : display_addr) || we_n !== !(cpu_sel && !wr_n && !inhibit))
                $fatal(1, "FAIL text memory %h", ba);
`ifdef ARGUS_GATE_TEST
            if (gate_ram_addr !== ram_addr || gate_we_n !== we_n)
                $fatal(1, "FAIL IC59 gate %h %b RTL %h %b", gate_ram_addr, gate_we_n, ram_addr, we_n);
`endif
        end
        ds5 = 0;
        h = 0;
`ifdef ARGUS_GATE_TEST
        addr_test = 0;
`endif
    end
endtask

task automatic tick;
    reg [9:0] expected;
    reg valid;
    begin
        #60;
        if (!rst && (pal_addr !== (cpu_cs ? cpu_addr : video_hold) || pal_valid !== (cpu_cs || valid_hold)))
            $fatal(1, "FAIL asynchronous CPU select at %t", $time);
        expected = video_hold;
        valid = valid_hold;
        if (pxl_cen) begin
            valid = text_addr[3:0] < 15 || tile_valid;
            if (text_addr[3:0] < 15) expected = 768 + {2'd0, text_addr};
            else if (tile_valid && tile_addr[3:0] < 15) expected = 256 + {2'd0, tile_addr};
            else expected = {2'd0, map_addr};
        end
        clk = 1;
        #80;
        clk = 0;
        #60;
        video_hold = rst ? 10'd0 : expected;
        valid_hold = !rst && valid;
        if (!rst) begin
            if (pal_addr !== (cpu_cs ? cpu_addr : expected) || pal_valid !== (cpu_cs || valid))
                $fatal(1, "FAIL arbitration at %t: got %h", $time, pal_addr);
`ifdef ARGUS_GATE_TEST
            if (gate_rom !== rom_addr || gate_text !== text_addr)
                $fatal(1, "FAIL text at %t: gate %h %h RTL %h %h", $time, gate_rom, gate_text, rom_addr, text_addr);
            if (pal_valid && (!$onehot(gate_drivers) || gate_pal !== pal_addr || gate_drivers[3] !== cpu_cs))
                $fatal(1, "FAIL priority at %t: drivers %b gate %h RTL %h", $time, gate_drivers, gate_pal, pal_addr);
`endif
        end
    end
endtask

task automatic phase(input [5:0] enables);
    begin
        {code_cen, attr_cen, row_cen, color_cen, byte_cen, pxl_cen} = enables;
        tick();
    end
endtask

task automatic sweep;
    reg [2:0] u, v;
    reg [13:0] address;
    reg [7:0] data;
    reg [3:0] pen;
    begin
        for (integer id = 0; id < 512; id++) begin
            for (integer dir = 0; dir < 4; dir++) begin
                ds5 = dir[1] ^ ~id[5];
                ram_data = id[7:0];
                phase(6'b100000);
                ram_data = {~id[0], id[8], ~id[5], dir[0] ^ ds5, ~id[3:0]};
                phase(6'b010000);
                flip_x = dir[0] ^ ds5;
                color = id[3:0] ^ id[7:4];
                ram_data = {3'b0, flip_x, color};
                phase(6'b100000);
                ram_data = ~ram_data;
                phase(6'b000100);
                for (integer y = 0; y < 8; y++) begin
                    scan_y = y[2:0];
                    v = dir[1] ? 3'd7 - scan_y : scan_y;
                    phase(6'b001000);
                    scan_y = ~scan_y;
                    for (integer x = 0; x < 8; x++) begin
                        u = dir[0] ? 3'd7 - x[2:0] : x[2:0];
                        h[2:1] = x[2:1];
                        h0 = x[0];
                        address = {id[8:0], v, u[2:1]};
                        #10;
                        if (rom_addr !== address) $fatal(1, "FAIL glyph address %h vs %h", rom_addr, address);
                        data = glyphs[address];
                        pen = u[0] ? data[3:0] : data[7:4];
                        if (!x[0]) begin
                            rom_data = data;
                            phase(6'b000010);
                            rom_data = ~data;
                        end
                        phase(6'b000001);
                        if (text_addr !== {color, pen}) $fatal(1, "FAIL glyph %h got %h expected %h%h", address, text_addr, color, pen);
                        seen[pen] = 1;
                        samples++;
                    end
                end
            end
        end
    end
endtask

task automatic capture;
    reg [7:0] code, attr, previous;
    reg expected_phase;
    begin
        ds5 = 0;
        rom_data = 8'ha5;
        h0 = 0;
        h = 2;
        expected_phase = 0;
        ram_data = 0;
        phase(6'b010000);
        phase(6'b000000);
`ifdef ARGUS_GATE_TEST
        scan_clocks = 1;
`endif
        for (integer n = 0; n < 65536; n++) begin
            code = n[7:0];
            attr = n[15:8] ^ n[7:0];
            for (integer p = 2; p < 10; p++) begin
                h = p[7:0];
                h0 = p[0];
                #5;
                if (ram_addr[0] !== (p[2] ? p[1] : ba[0])) $fatal(1, "FAIL RAM A0");
                ram_data = p >= 8 ? ~code : ram_addr[0] ? attr : code;
                if (p == 7) expected_phase = attr[4];
                phase({p == 5 || p == 7, p == 7, 1'b0, p == 9, p == 8, p == 2 && n != 0});
                if (rom_addr[1:0] !== (p[2:1] ^ {2{ds5 ^ expected_phase}}))
                    $fatal(1, "FAIL ROM14 byte order at H=%0d", p);
                if (p == 2 && n != 0 && text_addr !== previous)
                    $fatal(1, "FAIL previous attribute got %h expected %h", text_addr, previous);
`ifdef ARGUS_GATE_TEST
                if (gate_ram_addr[0] !== ram_addr[0]) $fatal(1, "FAIL gate A0");
                if (phase_n[1] !== (p[2:0] == 3'd0))
                    $fatal(1, "FAIL text grant clock H=%d", p);
                if ({phase_n[0], phase_n[2], phase_n[3]} !== {code_cen, attr_cen, color_cen})
                    $fatal(1, "FAIL fetch clock H=%d", p);
`endif
            end
            previous = {attr[3:0], attr[4] ? 4'h5 : 4'ha};
            if (rom_addr[13:5] !== {attr[6], code})
                $fatal(1, "FAIL capture code %h attr %h got %h", code, attr, rom_addr[13:5]);
`ifdef ARGUS_GATE_TEST
            if (gate_attr !== attr[7:5]) $fatal(1, "FAIL IC29 got %b expected %b", gate_attr, attr[7:5]);
            if (gate_latched !== attr[4:0]) $fatal(1, "FAIL IC28 got %h expected %h", gate_latched, attr[4:0]);
`endif
        end
        h0 = 0;
        h = 2;
        phase(6'b000001);
        if (text_addr !== previous) $fatal(1, "FAIL last attribute");
        $display("PASS IC26 to IC28 at Y7, 65536 code and attribute combinations");
    end
endtask

initial begin
    string file;
    addresses();
    for (integer i = 0; i < 4; i++) phase(6'b111111);
    rst = 0;
    phase(6'b000001);
    for (integer i = 0; i < 256; i++) begin
        ram_data = {4'd0, ~i[3:0]};
        phase(6'b100000);
        rom_data = i[7:0];
        phase(6'b000110);
        ram_data = 0;
        rom_data = 0;
        h0 = 1;
        phase(6'b000001);
        if (text_addr !== {~i[3:0], i[3:0]}) $fatal(1, "FAIL low pen %h", text_addr);
        tile_addr = {~i[7:4], i[7:4]};
        map_addr = i[7:0] ^ 8'h59;
        h0 = 0;
        phase(6'b000001);
        if (text_addr !== {~i[3:0], i[7:4]}) $fatal(1, "FAIL high pen %h", text_addr);
    end
    cpu_cs = 1;
    for (integer i = 0; i < 1024; i++) begin
        ba = i[10:0];
        map_addr = i[7:0];
        tile_addr = 8'hff;
        phase({5'd0, i[0]});
    end
    cpu_cs = 0;
    phase(6'b000000);
    for (integer i = 0; i < 256; i++) begin
        map_addr = i[7:0];
        tile_addr = 8'hff;
        phase(6'b000001);
        tile_addr = i[7:0];
        phase(6'b000001);
    end
    tile_valid = 0;
    tile_addr = 8'hc7;
    rom_data = 8'h12;
    phase(6'b000010);
    phase(6'b000001);
    if (pal_valid) $fatal(1, "FAIL floating tile bus marked valid");
    cpu_cs = 1;
    phase(6'b000000);
    cpu_cs = 0;
    phase(6'b000001);
    if (!pal_valid) $fatal(1, "FAIL floating tile bus hid opaque character");
    tile_valid = 1;
    if ($value$plusargs("rom=%s", file)) begin
        $readmemh(file, glyphs);
    end else begin
        for (integer i = 0; i < 16384; i++) glyphs[i] = i[7:0] ^ i[13:6];
    end
    sweep();
    if (seen != 16'hffff) $fatal(1, "FAIL missing pens %h", ~seen);
    capture();
    $display("PASS %0d glyph pixels, 256 pen pairs, 1024 CPU palette addresses, 32768 RAM states", samples);
    $finish;
end

endmodule
