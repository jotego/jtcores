/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_ram(
    input             clk, rst,
    input             cs, compact, rnw,
    input      [19:1] addr,
    input      [ 1:0] dsn,
    input      [15:0] dout,
    output     [15:0] din,
    output            ready,
    output     [19:1] ram_addr,
    output            ram_cs, ram_we,
    output     [ 1:0] ram_dsn,
    output     [15:0] ram_din,
    input      [15:0] ram_data,
    input             ram_ok
);

reg second, gap;
reg [7:0] first;
wire low = second || dsn[1];
wire both = compact && dsn==0;
wire [7:0] pair = low ? dout[7:0] : dout[15:8];
wire [7:0] pixels = {ram_data[11:8],ram_data[3:0]};

assign ram_addr = compact ? {addr[19:2],low} : addr;
assign ram_cs   = cs && !gap;
assign ram_we   = ram_cs && !rnw;
assign ram_dsn  = compact ? 2'b00 : dsn;
assign ram_din  = compact ? {4'd0,pair[7:4],4'd0,pair[3:0]} : dout;
assign din      = !compact ? ram_data : {second ? first : pixels,pixels};
assign ready    = ram_cs && ram_ok && (!both || second);

always @(posedge clk) begin
    if( rst || !cs ) begin
        second <= 0;
        gap    <= 0;
    end else begin
        gap <= 0;
        if( both && !second && ram_ok ) begin
            first  <= pixels;
            second <= 1;
            gap    <= 1;
        end
    end
end

endmodule
