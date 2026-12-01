/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 1-12-2026 */

module jtchkpop_video(
    input                rst, clk, pxl_cen,
    input        [ 7:0]  gfxmode,
    input        [ 3:0]  gfx_en,
    output       [ 9:0]  tx_addr,
    input        [ 7:0]  tx_data,
    output       [ 7:0]  spr_addr,
    input        [ 7:0]  spr_data,
    output       [13:1]  char_addr, obj_addr,
    output               char_cs, obj_cs,
    input        [15:0]  char_data, obj_data,
    input                char_ok, obj_ok,
    output       [14:2]  bmap_addr,
    output               bmap_cs,
    input        [31:0]  bmap_data,
    input                bmap_ok,
    input        [10:0]  prom_addr,
    input        [ 3:0]  prom_data,
    input                prom_we,
    output               lhbl, lvbl, hs, vs,
    output       [ 7:0]  red, green, blue
);

wire [ 8:0] h, v, vnext;
wire [ 7:0] x = h[7:0]-8'd64;
wire [ 2:0] color1, color2;
wire [ 5:0] char_pxl;
wire [ 4:0] obj_pxl;
wire [ 3:0] bmap_pxl;
wire        pre_lhbl, pre_lvbl;
wire        line_start = pxl_cen && h==9'd0;
wire        char_start = pxl_cen && h==9'd1;

jtframe_vtimer #(
    .HB_END   ( 9'd63  ),
    .HB_START ( 9'd319 ),
    .HCNT_END ( 9'd395 ),
    .HS_START ( 9'd340 ),
    .HS_END   ( 9'd367 ),
    .H_VNEXT  ( 9'd395 ),
    .H_VB     ( 9'd395 ),
    .VB_START ( 9'd239 ),
    .VB_END   ( 9'd15  ),
    .VCNT_END ( 9'd255 ),
    .VS_START ( 9'd246 ),
    .VS_END   ( 9'd249 )
) u_timer(
    .clk      ( clk      ),
    .pxl_cen  ( pxl_cen  ),
    .vdump    ( v        ),
    .vrender  ( vnext    ),
    .vrender1 (          ),
    .H        ( h        ),
    .Hinit    (          ),
    .Vinit    (          ),
    .LHBL     ( pre_lhbl ),
    .LVBL     ( pre_lvbl ),
    .HS       ( hs       ),
    .VS       ( vs       )
);

jtchkpop_char u_char(
    .rst      ( rst        ),
    .clk      ( clk        ),
    .pxl_cen  ( pxl_cen    ),
    .start    ( char_start ),
    .x        ( x          ),
    .next_y   ( vnext[7:0] ),
    .line     ( v[0]       ),
    .gfxmode  ( gfxmode    ),
    .color1   ( color1     ),
    .color2   ( color2     ),
    .tx_addr  ( tx_addr    ),
    .tx_data  ( tx_data    ),
    .rom_addr ( char_addr  ),
    .rom_cs   ( char_cs    ),
    .rom_data ( char_data  ),
    .rom_ok   ( char_ok    ),
    .pxl      ( char_pxl   )
);

jtchkpop_obj u_obj(
    .rst      ( rst        ),
    .clk      ( clk        ),
    .pxl_cen  ( pxl_cen    ),
    .start    ( line_start ),
    .lhbl     ( pre_lhbl   ),
    .x        ( x          ),
    .next_y   ( vnext[7:0] ),
    .flipx    ( gfxmode[0] ),
    .flipy    ( gfxmode[1] ),
    .ram_addr ( spr_addr   ),
    .ram_data ( spr_data   ),
    .color1   ( color1     ),
    .color2   ( color2     ),
    .rom_addr ( obj_addr   ),
    .rom_cs   ( obj_cs     ),
    .rom_data ( obj_data   ),
    .rom_ok   ( obj_ok     ),
    .pxl      ( obj_pxl    )
);

jtchkpop_bmap u_bmap(
    .rst      ( rst        ),
    .clk      ( clk        ),
    .pxl_cen  ( pxl_cen    ),
    .start    ( line_start ),
    .x        ( x          ),
    .next_y   ( vnext[7:0] ),
    .line     ( v[0]       ),
    .flipx    ( gfxmode[0] ),
    .flipy    ( gfxmode[1] ),
    .ram_addr ( bmap_addr  ),
    .ram_cs   ( bmap_cs    ),
    .ram_data ( bmap_data  ),
    .ram_ok   ( bmap_ok    ),
    .pxl      ( bmap_pxl   )
);

jtchkpop_colmix u_colmix(
    .clk       ( clk       ),
    .pxl_cen   ( pxl_cen   ),
    .pre_lhbl  ( pre_lhbl  ),
    .pre_lvbl  ( pre_lvbl  ),
    .gfx_en    ( gfx_en    ),
    .char_pxl  ( char_pxl  ),
    .obj_pxl   ( obj_pxl   ),
    .bmap_pxl  ( bmap_pxl  ),
    .prom_addr ( prom_addr ),
    .prom_data ( prom_data ),
    .prom_we   ( prom_we   ),
    .lhbl      ( lhbl      ),
    .lvbl      ( lvbl      ),
    .red       ( red       ),
    .green     ( green     ),
    .blue      ( blue      )
);

endmodule
