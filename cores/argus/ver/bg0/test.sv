/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1, pxl_cen = 0, flip = 0, scroll_wr = 0;
reg [8:0] h = 0;
reg [7:0] ly = 0, din = 0;
reg [1:0] addr = 0;
wire [14:0] index_addr, desc_addr;
wire [16:0] gfx_addr;
wire [7:0] index_byte, tile_data, gfx_data, map_addr, pal_addr;
reg [15:0] sx = 0;
reg [8:0] sy = 0;
int pixels = 0, pauses = 0;

function automatic [7:0] index_image(input [14:0] a);
    return a[0] ? a[9:2] ^ {a[13:10], a[14:11]} : a[8:1] + a[14:7];
endfunction

function automatic [7:0] descriptors(input [14:0] a);
    return a[0] ? a[14:7] + a[8:1] : a[13:6] ^ {a[3:1], a[14:10]};
endfunction

function automatic [7:0] patterns(input [16:0] a);
    return (a[16:9] ^ a[8:1]) + {a[3:0], a[7:4]};
endfunction

function automatic [7:0] pixel(input [15:0] x, input [8:0] y);
    reg [7:0] lo, hi, code, flags, pair_data;
    reg [6:0] row;
    reg [3:0] u, v;
    lo = index_image({x[15:4], y[8:7], 1'b0});
    hi = index_image({x[15:4], y[8:7], 1'b1});
    row = hi[7] ? 7'd127 - y[6:0] : y[6:0];
    code = descriptors({hi[2:0], lo, row[6:4], 1'b0});
    flags = descriptors({hi[2:0], lo, row[6:4], 1'b1});
    u = hi[6] != flags[4] ? 4'd15 - x[3:0] : x[3:0];
    v = flags[5] ? 4'd15 - row[3:0] : row[3:0];
    pair_data = patterns({flags[7:6], code, u[3], v, u[2:1]});
    return {flags[3:0], u[0] ? pair_data[3:0] : pair_data[7:4]};
endfunction

function automatic [15:0] position_at(input int hpos);
    int pos;
    pos = flip ? 511 - hpos : hpos - 256;
    if (hpos < 192) pos = flip ? 127 - hpos : hpos + 128;
    return sx + 16'(pos);
endfunction

function automatic [7:0] index_at(input int hpos, input bit high_byte, input [8:0] y);
    reg [15:0] x;
    x = position_at(hpos);
    return index_image({x[15:4], y[8:7], high_byte});
endfunction

function automatic [20:0] descriptor_at(input int index_h, input [8:0] y);
    reg [7:0] lo, hi;
    reg [6:0] row;
    lo = index_at(index_h - 3, 0, y);
    hi = index_at(index_h - 1, 1, y);
    row = y[6:0] ^ {7{hi[7]}};
    return {hi[6], row[3:0],
            descriptors({hi[2:0], lo, row[6:4], 1'b0}),
            descriptors({hi[2:0], lo, row[6:4], 1'b1})};
endfunction

function automatic [7:0] transient_pixel(input int hpos, input [8:0] y);
    int offset_phase, pair_h, code_h, color_h;
    reg pat_block_x, color_block_x, nibble;
    reg [7:0] code, attr, color_attr, pair_data;
    reg [3:0] row;
    reg [15:0] x;
    reg [2:0] u;
    reg [3:0] v;
    offset_phase = flip ? -int'(sx[2:0]) : int'(sx[2:0]);
    pair_h = hpos - 1 - ((hpos - 1 + offset_phase) & 1);
    code_h = pair_h - 1 - ((pair_h - 1 + offset_phase) & 7);
    color_h = hpos - 1 - ((hpos - 3 + offset_phase) & 7);
    {pat_block_x, row, code, attr} = descriptor_at(code_h - 4, y);
    x = position_at(pair_h - 1);
    u = x[3:1] ^ {3{pat_block_x ^ attr[4]}} ^ 3'b100;
    v = row ^ {4{attr[5]}};
    pair_data = patterns({attr[7:6], code, u[2], v, u[1:0]});
    {color_block_x, row, code, color_attr} = descriptor_at(color_h - 6, y);
    x = position_at(hpos - 1);
    nibble = x[0] ^ color_block_x ^ color_attr[4];
    return {color_attr[3:0], nibble ? pair_data[3:0] : pair_data[7:4]};
endfunction

assign index_byte = index_image(index_addr);
assign tile_data = descriptors(desc_addr);
assign gfx_data = patterns(gfx_addr);

jtargus_bg0 uut(.*);

task automatic tick;
    #5 clk = 1;
    #5 clk = 0;
endtask

task automatic check_registers;
    if ({uut.u_map.x_scroll, uut.u_map.map_scroll} !== {sx, sy})
        $fatal(1, "FAIL scroll capture at %t, addr=%d wr=%b", $time, addr, scroll_wr);
endtask

task automatic write_scroll(input [1:0] port, input [7:0] value);
    addr = port;
    scroll_wr = 1;
    din = ~value;
    tick();
    check_registers();
    din = value;
    tick();
    check_registers();
    scroll_wr = 0;
    din = ~value;
    tick();
    case (port)
        0: sx[7:0] = value;
        1: sx[15:8] = value;
        2: sy[7:0] = value;
        3: sy[8] = value[0];
    endcase
    check_registers();
endtask

task automatic scan;
    reg [15:0] x, captured_x;
    reg [8:0] y;
    reg [7:0] expected, before_edge;
    reg [54:0] held;
    y = sy + {1'b0, flip ? ~ly : ly};
    pxl_cen = 1;
    for (int i = 480; i < 512; i++) begin
        h = i[8:0];
        tick();
    end
    for (int i = 128; i < 512; i++) begin
        h = i[8:0];
        captured_x = position_at(i);
        x = position_at(i - 11);
        pxl_cen = 1;
        #1;
        before_edge = map_addr;
        tick();
        if (before_edge !== pal_addr) $fatal(1, "FAIL IC69 capture");
        pxl_cen = 0;
        if (index_addr[14:3] !== captured_x[15:4])
            $fatal(1, "FAIL index column H=%d X=%h flip=%b index=%h", i, captured_x, flip, index_addr);
        expected = i >= 200 && i <= 208 ? transient_pixel(i, y) : pixel(x, y);
        if (pal_addr !== expected)
            $fatal(1, "FAIL H=%d X=%h Y=%h flip=%b got %h expected %h", i, x, y, flip, pal_addr, expected);
        pixels++;
        held = {index_addr, desc_addr, gfx_addr, pal_addr};
        repeat ((i + int'(sx)) % 3) begin
            h = ~h;
            tick();
            if ({index_addr, desc_addr, gfx_addr, pal_addr} !== held) $fatal(1, "FAIL pixel pause");
            pauses++;
        end
    end
endtask

initial begin
    tick();
    rst = 0;
    for (int i = 0; i < 128; i++) begin
        write_scroll(i[1:0], 8'(i * 73 + i / 4));
        ly = 8'(i * 127 + 11);
        flip = 0;
        scan();
        flip = 1;
        scan();
    end
    rst = 1;
    ly = 0;
    flip = 0;
    tick();
    if ({index_addr, desc_addr, pal_addr} !== 0) $fatal(1, "FAIL reset");
    if (pixels != 98304 || pauses != 98304) $fatal(1, "FAIL coverage");
    $display("PASS Argus BG0: %0d pixels and %0d pauses", pixels, pauses);
    $finish;
end

endmodule
