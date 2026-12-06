/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 02-12-2026 */

module jttoobin_jsa_decode(
    input      [15:0] addr,
    input      [ 1:0] bank,
    input             rnw,
    input             phi2,
    output            rom_n,
    output            yam_n,
    output            rest_n,
    output            rest_sel,
    output            ram_n,
    output     [ 1:0] rom_bank,
    output            swr_n,
    output            srd_n
);

wire high_rom  = addr[15] || addr[14];
wire ram       = !high_rom && !addr[13];
wire io        = !high_rom && addr[13] && !addr[12];
wire yam       = io && !addr[11];
wire rest      = io && addr[11];

// 2L equations and physical pin mapping are in doc/jsa-2l-pal.md.
assign rom_n       = !(rnw && (high_rom || (addr[13] && addr[12])));
assign yam_n       = !yam;
assign rest_n      = !(phi2 && rest);
assign rest_sel    = rest;
assign ram_n       = !ram;
assign rom_bank[1] = addr[13] && (bank[1] || !addr[12] || high_rom);
assign rom_bank[0] = addr[12] && (bank[0] || !addr[13] || high_rom);
assign swr_n       = !(!rnw && phi2 && (ram || yam));
assign srd_n       = !((rnw && phi2 && (!rest || addr[9])) ||
                       (rest && (!phi2 || (!rnw && !addr[9]))));

endmodule
