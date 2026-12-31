/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 21-12-2026 */

module jtargus_objaddr(
    input  [ 7:0] x, draw_y, read_y,
    input         row_sel, flip,
    output        fx,
    output [12:0] addr,
    output [ 3:0] cs_n,
    output        pixel_half
);

wire [7:0] row;
wire [1:0] bank;

assign fx         = flip & row_sel;
assign row        = row_sel ? read_y ^ {8{flip}} : draw_y;
assign bank       = row[7:6];
assign addr       = {row[5:0], x[7:1] ^ {7{fx}}};
assign cs_n       = ~(4'b0001 << bank);
assign pixel_half = x[0] ^ fx;

endmodule
