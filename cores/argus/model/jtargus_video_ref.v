/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

module jtargus_video_ref(
    input             rst, clk, pxl_cen,
    input      [ 8:0] h, v,
    input      [ 7:0] ly,
    input             flip,
    input             wr,
    input      [12:0] addr,
    input      [ 7:0] din,
    output     [ 7:0] dout,
    input      [ 7:0] vl,
    output     [14:0] index_addr, desc_addr,
    output     [16:0] gfx_addr,
    input      [ 7:0] index_byte, tile_data, gfx_data,
    output     [13:0] text_addr,
    output     [14:0] bg1_addr,
    input      [ 7:0] text_data, bg1_data,
    output     [11:0] dac,
    output            valid
);

wire [7:0] map_px, text_px, tile_px, ram_data, pal_data;
wire       tile_valid;
wire       active = (h >= 9'd268 && v >= 9'd272 && v < 9'd496) ||
                    (h <  9'd140 && v >  9'd272 && v <= 9'd496);

assign dout = addr[12] ? ram_data : pal_data;

jtargus_bg0 u_bg0(
    .rst         ( rst                       ),
    .clk         ( clk                       ),
    .pxl_cen     ( pxl_cen                   ),
    .h           ( h                         ),
    .ly          ( ly                        ),
    .flip        ( flip                      ),
    .scroll_wr   ( wr && {addr[12:8],addr[4:3]}==7'h0c ),
    .addr        ( addr[1:0]                 ),
    .din         ( din                       ),
    .index_addr  ( index_addr                ),
    .desc_addr   ( desc_addr                 ),
    .gfx_addr    ( gfx_addr                  ),
    .index_byte  ( index_byte                ),
    .tile_data   ( tile_data                 ),
    .gfx_data    ( gfx_data                  ),
    .map_addr    ( map_px                    ),
    .pal_addr    (                           )
);

jtargus_layers u_layers(
    .rst        ( rst        ),
    .clk        ( clk        ),
    .pxl_cen    ( pxl_cen    ),
    .h          ( h          ),
    .v          ( v          ),
    .ly         ( ly         ),
    .flip       ( flip       ),
    .wr         ( wr         ),
    .addr       ( addr       ),
    .din        ( din        ),
    .ram_dout   ( ram_data   ),
    .text_addr  ( text_addr  ),
    .tile_addr  ( bg1_addr   ),
    .text_data  ( text_data  ),
    .tile_data  ( bg1_data   ),
    .text_px    ( text_px    ),
    .tile_px    ( tile_px    ),
    .tile_valid ( tile_valid )
);

jtargus_palette u_palette(
    .rst        ( rst        ),
    .clk        ( clk        ),
    .pxl_cen    ( pxl_cen    ),
    .wr         ( wr         ),
    .addr       ( addr       ),
    .din        ( din        ),
    .dout       ( pal_data   ),
    .map_px     ( map_px     ),
    .tile_px    ( tile_px    ),
    .text_px    ( text_px    ),
    .tile_valid ( tile_valid ),
    .vl         ( vl         ),
    .blank      ( !active    ),
    .dac        ( dac        ),
    .valid      ( valid      )
);

endmodule
