/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jttopspe_colmix(
    input      [12:0] road0_pixel,
    input      [12:0] road1_pixel,
    input      [12:0] fg_pixel,
    input      [12:0] bg_pixel,
    input      [12:0] obj_pixel,
    input      [31:0] road_color,
    input      [15:0] palette_data,
    output reg [13:1] palette_addr,
    output     [ 4:0] red, green, blue
);

reg [12:0] pixel;
reg [15:0] color;
reg [ 4:0] pen, road, roadside;
reg        tunnel;

always @* begin
    pixel = road0_pixel[3:0] != 4'd0 ? road0_pixel : road1_pixel;
    color = road0_pixel[3:0] != 4'd0 ? road_color[31:16] : road_color[15:0];

    tunnel   = &color[15:5];
    road     = tunnel ? 5'd14 : (color[4] ? 5'd9 : 5'd4);
    roadside = tunnel ? 5'd15 : (color[1] ? 5'd10 : 5'd5);
    pen      = {1'b0, pixel[3:0]} + (tunnel ? 5'd10 : 5'd0);

    case (pixel[3:0])
        4'd1, 4'd2: if (color[3]) pen = road;
        4'd3:       if (color[2]) pen = road;
        4'd4:       pen = road;
        4'd5:       pen = roadside;
        default: ;
    endcase

    palette_addr = fg_pixel[3:0] != 4'd0 ? fg_pixel :
                   obj_pixel[3:0] != 4'd0 && (!obj_pixel[12] || pixel[3:0] == 4'd0) ? {1'b0, obj_pixel[11:0]} :
                   pixel[3:0] == 4'd0 ? bg_pixel :
                   {pixel[12:4], 4'd0} + {8'd0, pen};
end

assign {blue, green, red} = palette_data[14:0];

endmodule
