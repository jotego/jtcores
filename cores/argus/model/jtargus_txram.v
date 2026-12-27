/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 21-12-2026 */

module jtargus_txram(
    input      [ 7:3] hcol,
    input      [ 5:3] vrow,
    input             h1, v7,
    input             ly6, invert,
    input             cpu_sel, wr_n, inhibit,
    input      [10:0] ba,
    output     [10:0] ram_addr,
    output            we_n
);

wire [9:0] cell_addr;

assign cell_addr = {hcol, v7, ly6, vrow} ^ {10{invert}};
assign ram_addr  = cpu_sel ? ba : {cell_addr, h1};
assign we_n      = ~cpu_sel | wr_n | inhibit;

endmodule
