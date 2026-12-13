/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jtangelk_colmix(
    input         visible, half,
    input  [ 7:0] layer_ctrl,
    input  [ 3:0] gfx_en,
    input  [ 7:0] bg0_pixel, bg1_pixel, text_pixel, obj_pixel,
    output reg [7:0] pal_index,
    input  [ 7:0] pal_low, pal_high,
    output [3:0] red, green, blue
);

wire [7:0] bg_pixel = half ? bg1_pixel : bg0_pixel;
wire bg_blank = half ? layer_ctrl[6] : layer_ctrl[7];

assign {blue, green, red} = visible ? {pal_high[3:0], pal_low} : 12'd0;

always @* begin
    pal_index = 8'h3f;
    if (gfx_en[0] && !bg_blank && bg_pixel[3:0] != 4'hf) pal_index = bg_pixel;
    if (gfx_en[3] && obj_pixel[3:0] != 4'hf) pal_index = obj_pixel;
    if (gfx_en[1] && !layer_ctrl[5] && text_pixel[3:0] != 0) pal_index = text_pixel;
end

endmodule
