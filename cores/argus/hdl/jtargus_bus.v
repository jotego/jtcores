/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

module jtargus_bus(
    input             rst, clk,
    input             busak_n, mreq_n, rfsh_n, rd_n, wr_n,
    input      [15:0] addr,
    input      [ 7:0] dout,
    output     [16:0] rom_addr,
    output reg        rom_cs, ram_cs, port_cs, video_cs,
    output reg        snd_cs, flip_cs, bank_cs,
    output reg [ 2:0] bank
);

reg  mem, io, ctrl;
reg  bank_l;
reg [2:0] bank_d;

assign rom_addr = addr[15] ? {bank + 3'd2, addr[13:0]} : {2'b0, addr[14:0]};

always @* begin
    mem      = !rst && busak_n && !mreq_n && rfsh_n;
    rom_cs   = mem && (!addr[15] || (!addr[14] && bank < 3'd6));
    ram_cs   = mem && addr[15:13] == 3'b111;
    io       = mem && addr[15:13] == 3'b110;
    port_cs  = io && addr[12:8] == 0 && !rd_n;
    video_cs = io && addr[12:8] >= 5'd3;
    ctrl     = io && addr[12:8] == 5'd2 && !wr_n;
    snd_cs   = ctrl && addr[1:0] == 2'd0;
    flip_cs  = ctrl && addr[1:0] == 2'd1;
    bank_cs  = ctrl && addr[1:0] == 2'd2;
end

always @(posedge clk) begin
    if (rst) begin
        bank   <= 0;
        bank_l <= 0;
        bank_d <= 0;
    end else begin
        bank_l <= bank_cs;
        if (bank_cs) bank_d <= dout[2:0];
        if (bank_l && !bank_cs) bank <= bank_d;
    end
end

endmodule
