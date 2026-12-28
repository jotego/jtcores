/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 21-12-2026 */

module jtargus_text(
    input             rst, clk,
    input             code_cen, attr_cen, row_cen, color_cen, byte_cen, pxl_cen,
    input      [ 7:0] ram_data,
    input      [ 2:0] scan_y,
    input             ds5, h2, h1,
    input             h0,
    output     [13:0] rom_addr,
    input      [ 7:0] rom_data,
    output reg [ 7:0] pal_addr
);

reg  [7:0] code_l, code, pixels;
reg  [3:0] palette;
reg  [2:0] row;
reg        bank, flip_l, flip_y_l, pair_phase;
wire [2:0] glyph_y;
wire [1:0] pair;
wire [3:0] pen;
wire       sel;

assign glyph_y  = row ^ {3{ds5 ^ flip_y_l}};
assign pair     = {h2, h1} ^ {2{pair_phase ^ ds5}};
assign rom_addr = {bank, code, glyph_y, pair};
assign sel      = h0 ^ flip_l ^ ds5;
assign pen      = sel ? pixels[3:0] : pixels[7:4];

always @(posedge clk) begin
    if (rst) begin
        code_l   <= 0;
        code     <= 0;
        bank     <= 0;
        row      <= 0;
        palette  <= 0;
        flip_l   <= 0;
        flip_y_l <= 0;
        pair_phase <= 0;
        pixels   <= 0;
        pal_addr <= 0;
    end else begin
        if (code_cen) code_l <= ram_data;
        if (attr_cen) begin
            code     <= code_l;
            bank     <= ram_data[6];
            flip_y_l <= ram_data[5];
            pair_phase <= ram_data[4];
        end
        if (row_cen) row <= scan_y;
        if (color_cen) begin
            palette <= code_l[3:0];
            flip_l  <= code_l[4];
        end
        if (byte_cen) pixels   <= rom_data;
        if (pxl_cen)  pal_addr <= {palette, pen};
    end
end

endmodule
