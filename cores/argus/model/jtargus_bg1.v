/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 21-12-2026 */

module jtargus_bg1(
    input             rst, clk,
    input             ram_cen, load_cen, color_cen, byte_cen, enable_cen,
    input      [ 7:0] ram_data,
    input      [ 3:0] scan_x, scan_y,
    input             enable_data,
    output     [14:0] rom_addr,
    input      [ 7:0] rom_data,
    output     [ 7:0] tile_addr,
    output reg        tile_valid
);

reg  [7:0] ram_l, code, pixels;
reg  [3:0] palette;
reg        row_flip, col_flip, nibble_flip;
wire [3:0] row, pen;
wire [1:0] pair;
wire       sel;

assign row       = scan_y ^ {4{row_flip}};
assign pair      = scan_x[2:1] ^ {2{col_flip}};
assign rom_addr  = {code, scan_x[3] ^ ~col_flip, row, pair};
assign sel       = scan_x[0] ^ nibble_flip;
assign pen       = sel ? pixels[3:0] : pixels[7:4];
assign tile_addr = {palette, pen};

always @(posedge clk) begin
    if (rst) begin
        ram_l       <= 0;
        code        <= 0;
        pixels      <= 0;
        palette     <= 0;
        row_flip    <= 0;
        col_flip    <= 0;
        nibble_flip <= 0;
        tile_valid  <= 0;
    end else begin
        if (ram_cen) ram_l <= ram_data;
        if (load_cen) begin
            code     <= ram_l;
            row_flip <= ram_data[5];
            col_flip <= ram_data[4];
        end
        if (color_cen) begin
            palette     <= ram_l[3:0];
            nibble_flip <= ram_l[4];
        end
        if (byte_cen)   pixels     <= rom_data;
        if (enable_cen) tile_valid <= enable_data;
    end
end

endmodule
