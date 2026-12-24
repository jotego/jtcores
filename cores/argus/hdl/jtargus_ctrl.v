/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

module jtargus_ctrl(
    input            rst, clk,
    input            snd_cs, flip_cs,
    input      [7:0] din,
    output reg [7:0] command,
    output reg       snd_rst
);

reg [7:0] data_l;
reg       snd_l, flip_l, rst_l;

always @(posedge clk) begin
    if (rst) begin
        data_l  <= 0;
        snd_l   <= 0;
        flip_l  <= 0;
        command <= 0;
        snd_rst <= 1;
        rst_l   <= 1;
    end else begin
        rst_l  <= 0;
        if (rst_l) snd_rst <= 0;
        snd_l  <= snd_cs;
        flip_l <= flip_cs;
        if (snd_cs || flip_cs) data_l <= din;
        if (snd_l && !snd_cs) command <= data_l;
        if (flip_l && !flip_cs) snd_rst <= data_l[4];
    end
end

endmodule
