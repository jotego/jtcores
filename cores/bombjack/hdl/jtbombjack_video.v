/* SPDX-FileCopyrightText: 2026 Chris Watson
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-11-2026 */

module jtbombjack_video(
    input             rst,
    input             clk,
    input             pxl_cen,
    output            HS,
    output            VS,
    output            LHBL,
    output            LVBL,
    input             flip,
    input             flip_fix,
    input      [ 3:0] objlo,
    input      [ 3:0] objhi,
    input      [ 4:0] bgsel,

    output     [10:1] vrd_addr,
    input      [15:0] vrd_data,
    output     [ 6:2] ord_addr,
    input      [31:0] ord_data,
    output     [ 7:1] prd_addr,
    input      [15:0] prd_data,
    output     [12:0] map_addr,
    input      [ 7:0] map_data,

    output     [14:2] char_addr,
    input      [31:0] char_data,
    input             char_ok,
    output     [14:2] scr_addr,
    input      [31:0] scr_data,
    input             scr_ok,
    output     [14:2] obj_addr,
    output            obj_cs,
    input      [31:0] obj_data,
    input             obj_ok,

    output     [ 8:0] hdump,
    output     [ 3:0] red,
    output     [ 3:0] green,
    output     [ 3:0] blue,
    input      [ 3:0] gfx_en
);

wire [8:0] vdump, vrender;
wire [7:0] obj_pxl;
wire [6:0] char_pxl, bg_pxl;

jtframe_vtimer #(
    .HCNT_START ( 9'h080 ),
    .HCNT_END   ( 9'h1ff ),
    .HB_END     ( 9'h102 ),
    .HB_START   ( 9'h082 ),
    .HS_START   ( 9'h0b0 ),
    .HS_END     ( 9'h0d0 ),
    .V_START    ( 9'h0f8 ),
    .VCNT_END   ( 9'h1ff ),
    .VB_START   ( 9'h1ef ),
    .VB_END     ( 9'h10f ),
    .VS_START   ( 9'h0f8 ),
    .VS_END     ( 9'h100 )
) u_vtimer(
    .clk      ( clk     ),
    .pxl_cen  ( pxl_cen ),
    .vdump    ( vdump   ),
    .vrender  ( vrender ),
    .vrender1 (         ),
    .H        ( hdump   ),
    .Hinit    (         ),
    .Vinit    (         ),
    .LHBL     ( LHBL    ),
    .LVBL     ( LVBL    ),
    .HS       ( HS      ),
    .VS       ( VS      )
);

jtbombjack_char u_char(
    .rst      ( rst       ),
    .clk      ( clk       ),
    .pxl_cen  ( pxl_cen   ),
    .hdump    ( hdump     ),
    .vdump    ( vdump     ),
    .flip     ( flip      ),
    .vrd_addr ( vrd_addr  ),
    .vrd_data ( vrd_data  ),
    .rom_addr ( char_addr ),
    .rom_data ( char_data ),
    .rom_ok   ( char_ok   ),
    .pxl      ( char_pxl  )
);

jtbombjack_bg u_bg(
    .rst      ( rst      ),
    .clk      ( clk      ),
    .pxl_cen  ( pxl_cen  ),
    .hdump    ( hdump    ),
    .vdump    ( vdump    ),
    .flip     ( flip     ),
    .bgsel    ( bgsel    ),
    .map_addr ( map_addr ),
    .map_data ( map_data ),
    .rom_addr ( scr_addr ),
    .rom_data ( scr_data ),
    .rom_ok   ( scr_ok   ),
    .pxl      ( bg_pxl   )
);

jtbombjack_obj u_obj(
    .rst      ( rst        ),
    .clk      ( clk        ),
    .pxl_cen  ( pxl_cen    ),
    .HS       ( HS         ),
    .hdump    ( hdump      ),
    .vrender  ( vrender    ),
    .flip     ( flip       ),
    .flip_fix ( flip_fix   ),
    .objlo    ( objlo      ),
    .objhi    ( objhi      ),
    .ord_addr ( ord_addr   ),
    .ord_data ( ord_data   ),
    .rom_addr ( obj_addr   ),
    .rom_cs   ( obj_cs     ),
    .rom_data ( obj_data   ),
    .rom_ok   ( obj_ok     ),
    .pxl      ( obj_pxl    )
);

jtbombjack_colmix u_colmix(
    .rst      ( rst      ),
    .clk      ( clk      ),
    .pxl_cen  ( pxl_cen  ),
    .LHBL     ( LHBL     ),
    .LVBL     ( LVBL     ),
    .obj_pxl  ( obj_pxl  ),
    .char_pxl ( char_pxl ),
    .bg_pxl   ( bg_pxl   ),
    .prd_addr ( prd_addr ),
    .prd_data ( prd_data ),
    .red      ( red      ),
    .green    ( green    ),
    .blue     ( blue     ),
    .gfx_en   ( gfx_en   )
);

endmodule
