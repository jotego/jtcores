/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

module jtargus_map(
    input            clk, rst,
    input      [7:0] ly, scroll_data,
    input            invert_y, invert_msb,
    input            half_xor,
    input            map_we, map_high_we, ram_we,
    input            low_cen, index_cen, code_cen,
    input      [7:0] index_byte,
    output           low_d3, low_d6,
    output reg       high_d3,
    input      [7:0] tile_data,
    input      [8:0] scan_x,
    input            x_low_we, x_high_we, x_cen,
    output     [2:0] phase_x,
    output           reverse_x,
    output    [13:0] index_word, desc_word,
    output    [16:0] gfx_addr,
    output     [1:0] map_group,
    output reg [1:0] gfx_bank,
    output reg [7:0] tile_code,
    output reg [2:0] desc_hi,
    output reg [7:0] desc_lo,
    output     [2:0] desc_row, ram_row,
    output     [3:0] gfx_y,
    output     [2:0] gfx_x,
    input            byte_cen, color_cen, attr_cen, pxl_cen,
    input      [7:0] gfx_data,
    output     [7:0] map_addr,
    output reg [7:0] pal_addr
);

wire extend_x = scan_x[8] & scan_x[6];
reg [15:0] x_scroll, map_x;
reg  [8:0] map_scroll;
reg  [7:0] ram_scroll, pixels;
reg  [7:0] tile_q;
reg  [3:0] palette;
reg  [7:0] low_q;
reg        block_x, block_y, flip_y, flip_x, invert_x, invert_sel;
wire [7:0] scan_y, ram_y;
wire [8:0] map_y;
wire [3:0] pen;
wire       sel;

assign low_d3   = low_q[3];
assign low_d6   = low_q[6];
assign scan_y   = ly ^ {invert_msb, {7{invert_y}}};
assign map_y    = {1'b0, scan_y} + map_scroll;
assign ram_y    = scan_y + ram_scroll;
assign map_group = map_y[8:7];
assign desc_row = map_y[6:4] ^ {3{block_y}};
assign ram_row  = ram_y[6:4];
assign gfx_y    = map_y[3:0] ^ {4{flip_y}};
assign phase_x    = map_x[2:0];
assign reverse_x  = flip_x ^ invert_x;
assign index_word = {map_x[15:4], map_group};
assign desc_word  = {desc_hi, desc_lo, desc_row};
assign gfx_addr   = {gfx_bank, tile_code, gfx_x[2], gfx_y, gfx_x[1:0]};
assign gfx_x    = map_x[3:1] ^ {half_xor, {2{reverse_x}}};
assign sel      = map_x[0] ^ invert_sel;
assign map_addr = {palette, pen};
assign pen      = sel ? pixels[3:0] : pixels[7:4];

always @(posedge clk) begin
    if (rst) begin
        map_x      <= 0;
        x_scroll   <= 0;
        map_scroll <= 0;
        ram_scroll <= 0;
        low_q      <= 0;
        desc_hi    <= 0;
        desc_lo    <= 0;
        block_x    <= 0;
        block_y    <= 0;
        high_d3    <= 0;
        flip_y     <= 0;
        flip_x     <= 0;
        gfx_bank   <= 0;
        tile_code  <= 0;
        tile_q     <= 0;
        palette    <= 0;
        invert_x   <= 0;
        invert_sel <= 0;
        pixels     <= 0;
        pal_addr   <= 0;
    end else begin
        if (x_low_we) x_scroll[7:0] <= scroll_data;
        if (x_high_we) x_scroll[15:8] <= scroll_data;
        if (x_cen) map_x <= {{7{extend_x}}, scan_x} + x_scroll;
        if (map_we) map_scroll[7:0] <= scroll_data;
        if (map_high_we) map_scroll[8] <= scroll_data[0];
        if (ram_we) ram_scroll <= scroll_data;
        if (low_cen) low_q <= index_byte;
        if (index_cen) begin
            desc_lo <= low_q;
            {high_d3, desc_hi} <= index_byte[3:0];
            block_x <= index_byte[6];
            block_y <= index_byte[7];
        end
        if (code_cen) begin
            invert_x  <= block_x;
            flip_y    <= block_y ^ tile_data[5];
            flip_x    <= tile_data[4];
            gfx_bank  <= tile_data[7:6];
            tile_code <= tile_q;
        end
        if (color_cen) tile_q <= tile_data;
        if (attr_cen) begin
            palette    <= tile_q[3:0];
            invert_sel <= reverse_x;
        end
        if (byte_cen) pixels   <= gfx_data;
        if (pxl_cen)  pal_addr <= map_addr;
    end
end

endmodule
