/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 21-12-2026 */

module jtargus_objrom(
    input             rst, clk, byte_cen,
    input      [ 9:0] code,
    input      [ 7:0] dc,
    input             x_rev, y_rev, swap,
    input      [ 7:0] rom_data,
    output     [16:0] rom_addr,
    output     [ 3:0] px
);

reg  [7:0] pair;
wire [2:0] col = dc[3:1] ^ {3{x_rev}};
wire [3:0] row = dc[7:4] ^ {4{y_rev}};

assign rom_addr = {code, col[2], row, col[1:0]};
assign px = (dc[0] ^ swap) ? pair[3:0] : pair[7:4];

always @(posedge clk) begin
    if (rst) pair <= 0;
    else if (byte_cen) pair <= rom_data;
end

endmodule
