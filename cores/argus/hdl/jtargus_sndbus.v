/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

module jtargus_sndbus(
    input      [15:0] addr,
    input             mreq_n, iorq_n, rd_n,
    input      [ 7:0] rom_data, ram_data, command, status,
    output reg        rom_cs, ram_cs, latch_cs, ym_cs,
    output reg [ 7:0] din
);

always @* begin
    rom_cs   = !mreq_n && !addr[15];
    ram_cs   = !mreq_n && addr[15:14] == 2'b10;
    latch_cs = !mreq_n && addr[15:14] == 2'b11 && !rd_n;
    ym_cs    = !iorq_n && !addr[7];

    din = 8'hff;
    if (!rd_n) begin
        if      (rom_cs)   din = rom_data;
        else if (ram_cs)   din = ram_data;
        else if (latch_cs) din = command;
        else if (ym_cs)    din = status;
    end
end

endmodule
