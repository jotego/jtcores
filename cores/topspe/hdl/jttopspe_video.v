/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jttopspe_video(
    input             rst,
    input             clk,
    input             pxl_cen,
    input      [ 1:0] chip_flip,
    input      [ 8:0] road0_x, road0_y,
    input      [ 8:0] road1_x, road1_y,
    input      [ 8:0] fg_x, fg_y, bg_x, bg_y,
    output     [15:2] raster_addr,
    input      [31:0] raster_data,
    output     [13:1] palette_addr,
    input      [15:0] palette_data,

    output     [15:2] tile0ram_addr,
    input      [31:0] tile0ram_data,
    output     [17:2] tile0_addr,
    output            tile0_cs,
    input      [31:0] tile0_data,
    input             tile0_ok,

    output     [15:2] tile1ram_addr,
    input      [31:0] tile1ram_data,
    output     [17:2] tile1_addr,
    output            tile1_cs,
    input      [31:0] tile1_data,
    input             tile1_ok,

    output     [11:2] desc_addr,
    input      [31:0] desc_data,
    output     [15:2] map_addr,
    input      [31:0] map_data,
    output     [20:3] obj_addr,
    output            obj_cs,
    input      [63:0] obj_data,
    input             obj_ok,

    output            HS, VS, LHBL, LVBL,
    output     [ 4:0] red, green, blue
);

localparam [8:0] HEND = 9'd423;

wire [ 8:0] hdump, vrender, draw_line;
wire [ 7:0] raster_index = vrender[7:0] - 8'd2;
wire [ 8:0] tile_row = vrender - 9'd8;
wire        tile_active = vrender >= 9'd16 && vrender <= 9'd255;
wire [12:0] road0_pixel, road1_pixel, fg_pixel, bg_pixel, obj_pixel;
wire [ 4:0] mix_r, mix_g, mix_b;
wire        tile_init = pxl_cen && hdump == 9'd319;
wire        pxl_start = pxl_cen && hdump == HEND-9'd8;
wire        line_cen = pxl_cen && hdump == HEND;
reg  [31:0] road_color;

assign raster_addr        = {6'd0, raster_index};
assign {red, green, blue} = LHBL && LVBL ? {mix_r, mix_g, mix_b} : 15'd0;

always @(posedge clk) begin
    if (rst)           road_color <= 0;
    else if (line_cen) road_color <= raster_data;
end

jtframe_vtimer #(
    .VB_START ( 9'd255 ),
    .VB_END   ( 9'd15  ),
    .VS_START ( 9'd257 ),
    .VS_END   ( 9'd260 ),
    .VCNT_END ( 9'd261 ),
    .HB_START ( 9'd319 ),
    .HB_END   ( HEND   ),
    .HS_START ( 9'd356 ),
    .HS_END   ( 9'd386 ),
    .H_VB     ( HEND   ),
    .H_VNEXT  ( HEND   ),
    .HCNT_END ( HEND   )
) u_vtimer(
    .clk      ( clk       ),
    .pxl_cen  ( pxl_cen   ),
    .vdump    (           ),
    .vrender  ( vrender   ),
    .vrender1 ( draw_line ),
    .H        ( hdump     ),
    .Hinit    (           ),
    .Vinit    (           ),
    .LHBL     ( LHBL      ),
    .LVBL     ( LVBL      ),
    .HS       ( HS        ),
    .VS       ( VS        )
);

pc080sn #(
    .CODEW ( 13 ),
    .PALW  ( 9  )
) u_chip0(
    .rst          ( rst              ),
    .clk          ( clk              ),
    .pxl_cen      ( pxl_cen          ),
    .hinit        ( tile_init        ),
    .pxl_start    ( pxl_start        ),
    .line_active  ( tile_active      ),
    .flip         ( chip_flip[0]     ),
    .vdump        ( tile_row         ),
    .bg_hoff      ( fg_x - 9'd16     ),
    .bg_voff      ( fg_y             ),
    .fg_hoff      ( road0_x - 9'd16  ),
    .fg_voff      ( road0_y          ),
    .ram_addr     ( tile0ram_addr    ),
    .ram_data     ( tile0ram_data    ),
    .ram_cs       (                  ),
    .ram_ok       ( 1'b1             ),
    .rom_addr     ( tile0_addr       ),
    .rom_data     ( tile0_data       ),
    .rom_cs       ( tile0_cs         ),
    .rom_ok       ( tile0_ok         ),
    .bg_pxl       ( fg_pixel         ),
    .fg_pxl       ( road0_pixel      )
);

pc080sn #(
    .CODEW ( 13 ),
    .PALW  ( 9  )
) u_chip1(
    .rst          ( rst              ),
    .clk          ( clk              ),
    .pxl_cen      ( pxl_cen          ),
    .hinit        ( tile_init        ),
    .pxl_start    ( pxl_start        ),
    .line_active  ( tile_active      ),
    .flip         ( chip_flip[1]     ),
    .vdump        ( tile_row         ),
    .bg_hoff      ( road1_x - 9'd16  ),
    .bg_voff      ( road1_y          ),
    .fg_hoff      ( bg_x - 9'd16     ),
    .fg_voff      ( bg_y             ),
    .ram_addr     ( tile1ram_addr    ),
    .ram_data     ( tile1ram_data    ),
    .ram_cs       (                  ),
    .ram_ok       ( 1'b1             ),
    .rom_addr     ( tile1_addr       ),
    .rom_data     ( tile1_data       ),
    .rom_cs       ( tile1_cs         ),
    .rom_ok       ( tile1_ok         ),
    .bg_pxl       ( road1_pixel      ),
    .fg_pxl       ( bg_pixel         )
);

jttopspe_obj u_obj(
    .rst       ( rst       ),
    .clk       ( clk       ),
    .pxl_cen   ( pxl_cen   ),
    .line_cen  ( line_cen  ),
    .hdump     ( hdump     ),
    .draw_line ( draw_line ),
    .desc_addr ( desc_addr ),
    .desc_data ( desc_data ),
    .map_addr  ( map_addr  ),
    .map_data  ( map_data  ),
    .rom_addr  ( obj_addr  ),
    .rom_cs    ( obj_cs    ),
    .rom_data  ( obj_data  ),
    .rom_ok    ( obj_ok    ),
    .pixel     ( obj_pixel )
);

jttopspe_colmix u_colmix(
    .road0_pixel  ( road0_pixel  ),
    .road1_pixel  ( road1_pixel  ),
    .fg_pixel     ( fg_pixel     ),
    .bg_pixel     ( bg_pixel     ),
    .obj_pixel    ( obj_pixel    ),
    .road_color   ( road_color   ),
    .palette_data ( palette_data ),
    .palette_addr ( palette_addr ),
    .red          ( mix_r        ),
    .green        ( mix_g        ),
    .blue         ( mix_b        )
);

endmodule
