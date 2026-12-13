/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jtangelk_video(
    input         rst, clk, pxl_cen, flip,
    input  [ 3:0] gfx_en,
    input  [ 4:0] bg0_bank, bg1_bank,
    input  [ 7:0] bg0_scroll, bg1_scroll, layer_ctrl,
    input  [ 1:0] text_bank,
    output [11:0] vram_addr,
    input  [ 7:0] vram_data,
    output [ 7:0] sprite_addr,
    input  [ 7:0] sprite_data,
    output [ 7:0] pal_index,
    input  [ 7:0] pal_low, pal_high,
    output [14:2] text_addr,
    output [17:2] bg0_addr, bg1_addr,
    output [15:2] obj_addr,
    input  [31:0] text_data, bg0_data, bg1_data, obj_data,
    input         text_ok, bg0_ok, bg1_ok, obj_ok,
    output        text_cs, bg0_cs, bg1_cs, obj_cs,
    output [ 3:0] red, green, blue,
    output        hs, vs, lhbl, lvbl
);

localparam [8:0] H_TOTAL = 9'd384, H_LAST = H_TOTAL - 9'd1, RENDER_LEAD = 9'd1;

wire [ 8:0] h, v, vrender;
wire        line_start;
wire [ 8:0] render_x = h[8] ? h - H_TOTAL + RENDER_LEAD : h + RENDER_LEAD;
wire [ 8:0] ahead = render_x + 9'd8;
reg         half;
wire [ 9:0] bg0_tile_addr, bg1_tile_addr, text_tile_addr;
wire [ 7:0] bg0_pixel, bg1_pixel, text_pixel, obj_pixel;
reg  [ 1:0] fetch_slot;
reg  [ 7:0] bg0_tile, bg1_tile, text_tile;

assign vram_addr = fetch_slot == 2'd0 ? {2'd0, bg0_tile_addr} :
                   fetch_slot == 2'd1 ? {2'd1, bg1_tile_addr} :
                                        {2'd2, text_tile_addr};

always @(posedge clk) if (pxl_cen) half <= render_x[7] ^ flip;

always @(posedge clk) begin
    if (rst) begin
        fetch_slot <= 0;
        bg0_tile   <= 0;
        bg1_tile   <= 0;
        text_tile  <= 0;
    end else begin
        fetch_slot <= fetch_slot + 1'd1;
        case (fetch_slot)
            2'd1: bg0_tile  <= vram_data;
            2'd2: bg1_tile  <= vram_data;
            2'd3: text_tile <= vram_data;
            default: ;
        endcase
    end
end

function [31:0] tile_planes(input [31:0] packed_row);
    integer bitplane, pixel;
    begin
        for (bitplane=0; bitplane<4; bitplane=bitplane+1)
            for (pixel=0; pixel<8; pixel=pixel+1)
                tile_planes[bitplane*8+7-pixel] = packed_row[((pixel*4)^4)+bitplane];
    end
endfunction

jtframe_vtimer #(
    .V_START  ( 9'd0   ),
    .VCNT_END ( 9'd263 ),
    .VB_START ( 9'd247 ),
    .VB_END   ( 9'd7   ),
    .VS_START ( 9'd258 ),
    .VS_END   ( 9'd261 ),
    .HCNT_END ( H_LAST ),
    .HB_START ( 9'd255 ),
    .HB_END   ( H_LAST ),
    .HS_START ( 9'd305 ),
    .HS_END   ( 9'd333 ),
    .H_VNEXT  ( 9'd255 ),
    .H_VB     ( 9'd255 ),
    .HINIT    ( 9'd256 )
) u_timer(
    .clk      ( clk        ),
    .pxl_cen  ( pxl_cen    ),
    .vdump    ( v          ),
    .vrender  ( vrender    ),
    .vrender1 (            ),
    .H        ( h          ),
    .Hinit    ( line_start ),
    .Vinit    (            ),
    .LHBL     ( lhbl       ),
    .LVBL     ( lvbl       ),
    .HS       ( hs         ),
    .VS       ( vs         )
);

jtframe_scroll #(
    .VA        ( 10 ),
    .CW        ( 13 ),
    .MAP_HW    ( 8  ),
    .MAP_VW    ( 8  ),
    .HJUMP     ( 1  ),
    .XOR_HFLIP ( 1  )
) u_bg0(
    .rst       ( rst                   ),
    .clk       ( clk                   ),
    .pxl_cen   ( pxl_cen               ),
    .hs        ( hs                    ),
    .vdump     ( v                     ),
    .hdump     ( ahead                 ),
    .blankn    ( lvbl                  ),
    .flip      ( flip                  ),
    .scrx      ( bg0_scroll            ),
    .scry      ( 8'd0                  ),
    .vram_addr ( bg0_tile_addr         ),
    .code      ( {bg0_bank, bg0_tile}  ),
    .pal       ( 4'd0                  ),
    .hflip     ( 1'b0                  ),
    .vflip     ( 1'b0                  ),
    .rom_addr  ( bg0_addr              ),
    .rom_data  ( tile_planes(bg0_data) ),
    .rom_cs    ( bg0_cs                ),
    .rom_ok    ( bg0_ok                ),
    .pxl       ( bg0_pixel             )
);

jtframe_scroll #(
    .VA        ( 10 ),
    .CW        ( 13 ),
    .MAP_HW    ( 8  ),
    .MAP_VW    ( 8  ),
    .HJUMP     ( 1  ),
    .XOR_HFLIP ( 1  )
) u_bg1(
    .rst       ( rst                   ),
    .clk       ( clk                   ),
    .pxl_cen   ( pxl_cen               ),
    .hs        ( hs                    ),
    .vdump     ( v                     ),
    .hdump     ( ahead                 ),
    .blankn    ( lvbl                  ),
    .flip      ( flip                  ),
    .scrx      ( bg1_scroll            ),
    .scry      ( 8'd0                  ),
    .vram_addr ( bg1_tile_addr         ),
    .code      ( {bg1_bank, bg1_tile}  ),
    .pal       ( 4'd1                  ),
    .hflip     ( 1'b0                  ),
    .vflip     ( 1'b0                  ),
    .rom_addr  ( bg1_addr              ),
    .rom_data  ( tile_planes(bg1_data) ),
    .rom_cs    ( bg1_cs                ),
    .rom_ok    ( bg1_ok                ),
    .pxl       ( bg1_pixel             )
);

jtframe_tilemap #(
    .VA        ( 10 ),
    .CW        ( 10 ),
    .HJUMP     ( 1  ),
    .FLIP_MSB  ( 0  ),
    .XOR_HFLIP ( 1  )
) u_text(
    .rst       ( rst                    ),
    .clk       ( clk                    ),
    .pxl_cen   ( pxl_cen                ),
    .vdump     ( v                      ),
    .hdump     ( ahead                  ),
    .blankn    ( lvbl                   ),
    .flip      ( flip                   ),
    .vram_addr ( text_tile_addr         ),
    .code      ( {text_bank, text_tile} ),
    .pal       ( 4'd3                   ),
    .hflip     ( 1'b0                   ),
    .vflip     ( 1'b0                   ),
    .rom_addr  ( text_addr              ),
    .rom_data  ( tile_planes(text_data) ),
    .rom_cs    ( text_cs                ),
    .rom_ok    ( text_ok                ),
    .pxl       ( text_pixel             )
);

jtangelk_obj u_objects(
    .rst        ( rst                                  ),
    .clk        ( clk                                  ),
    .pxl_cen    ( pxl_cen                              ),
    .line_start ( line_start                           ),
    .active     ( vrender >= 9'd8 && vrender <= 9'd247 ),
    .read_line  ( lhbl                                 ),
    .flip       ( flip                                 ),
    .vrender    ( vrender                              ),
    .xpos       ( h[7:0]                               ),
    .attr_addr  ( sprite_addr                          ),
    .attr_data  ( sprite_data                          ),
    .rom_addr   ( obj_addr                             ),
    .rom_cs     ( obj_cs                               ),
    .rom_data   ( obj_data                             ),
    .rom_ok     ( obj_ok                               ),
    .pixel      ( obj_pixel                            )
);

jtangelk_colmix u_colors(
    .visible    ( lhbl && lvbl ),
    .half       ( half         ),
    .layer_ctrl ( layer_ctrl   ),
    .gfx_en     ( gfx_en       ),
    .bg0_pixel  ( bg0_pixel    ),
    .bg1_pixel  ( bg1_pixel    ),
    .text_pixel ( text_pixel   ),
    .obj_pixel  ( obj_pixel    ),
    .pal_index  ( pal_index    ),
    .pal_low    ( pal_low      ),
    .pal_high   ( pal_high     ),
    .red        ( red          ),
    .green      ( green        ),
    .blue       ( blue         )
);

endmodule
