/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_subbus(
    input      [23:1] addr,
    input      [ 1:0] dsn,
    input             asn, rnw, cpu_space,
    input      [15:0] rom_data, ram_data,
    input      [ 7:0] share_data,
    output     [15:0] din,
    output            rom_cs, ram_cs, share_cs, irq_cs, compact,
    output     [19:1] ram_addr
);

wire bus    = !asn && !(&dsn) && !cpu_space;
wire work   = bus && addr[23:18]==6'h02;
wire direct = bus && addr[23:16]>=8'h19 && addr[23:16]<=8'h1d;

assign rom_cs   = bus && rnw && addr[23:15]==0;
assign share_cs = bus && !dsn[0] && addr[23:12]==12'h100;
assign irq_cs   = bus && !rnw && addr[23:20]==4'h3;
assign compact  = bus && addr[23:15]==9'h030;
assign ram_cs   = work || direct || compact;
assign ram_addr = work    ? {2'd0,addr[17:1]} :
                  compact ? {4'h4,addr[14:1],1'b0} :
                            {addr[19:16]-4'h5,addr[15:1]};

assign din = rom_cs   ? rom_data :
             ram_cs   ? ram_data :
             share_cs ? {8'h00, share_data} : 16'h0000;

endmodule
