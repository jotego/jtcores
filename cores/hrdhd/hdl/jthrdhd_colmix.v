/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jthrdhd_colmix(
    input             rst, clk, pxl_cen,
    input      [ 7:0] pixel,
    output     [ 8:0] palette_addr,
    input      [ 7:0] palette_data,
    output reg [11:0] rgb
);

reg [2:0] phase;
reg [7:0] rg;
assign palette_addr = {pixel, phase == 3'd2 || phase == 3'd3};

always @(posedge clk) begin
    if (rst) begin
        phase <= 0;
        rgb   <= 0;
    end else begin
        if (pxl_cen) phase <= 0;
        else if (phase != 3'd5) phase <= phase + 3'd1;
        if (phase == 3'd2) rg  <= palette_data;
        if (phase == 3'd4) rgb <= {rg, palette_data[7:4]};
    end
end

endmodule
