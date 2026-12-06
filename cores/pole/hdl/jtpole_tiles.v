/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Alpha and background tile layers (sheet 13A). See doc/video.md

module jtpole_tiles #(parameter
    MAP_HW  = 8,    // map width in pixels, log2
    MAP_VW  = 8,    // map height in pixels, log2
    COLSCAN = 0     // 1 for the background, scanned by columns
)(
    input              rst,
    input              clk,
    input              pxl_cen,

    input  [MAP_HW-1:0] hpos,
    input  [MAP_VW-1:0] vpos,
    input              code8_en,    // 0 clears code bit 8 (CHA14)
    input              pal_en,      // 0 clears the colour (CHA13-8)

    output [MAP_HW+MAP_VW-7:0] vram_addr,
    input       [15:0] vram_data,

    output      [11:0] rom_addr,
    output             rom_cs,
    input              rom_ok,
    input       [15:0] rom_data,

    output       [7:0] pxl
);

localparam VA = MAP_HW+MAP_VW-6;

wire [VA-1:0] scan_addr;
wire   [15:0] rom_sort;
wire    [8:0] code;
wire    [5:0] pal;

// planes in jtframe_tilemap order: pen bit 1 byte, pen bit 0 byte
assign rom_sort  = { rom_data[7:4], rom_data[15:12], rom_data[3:0], rom_data[11:8] };
assign code      = { vram_data[14] & code8_en, vram_data[7:0] };
assign pal       = vram_data[13:8] & {6{pal_en}};
assign vram_addr = COLSCAN==1 ? { scan_addr[MAP_HW-4:0], scan_addr[VA-1-:MAP_VW-3] } : scan_addr;

jtframe_tilemap #(
    .VA         ( VA        ),
    .CW         ( 9         ),
    .BPP        ( 2         ),
    .MAP_HW     ( MAP_HW    ),
    .MAP_VW     ( MAP_VW    ),
    .HDUMPW     ( MAP_HW    ),
    .VDUMPW     ( MAP_VW    )
) u_tilemap(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( pxl_cen   ),

    .vdump      ( vpos      ),
    .hdump      ( hpos      ),
    .blankn     ( 1'b1      ),
    .flip       ( 1'b0      ),

    .vram_addr  ( scan_addr ),

    .code       ( code      ),
    .pal        ( pal       ),
    .hflip      ( 1'b0      ),
    .vflip      ( 1'b0      ),

    .rom_addr   ( rom_addr  ),
    .rom_data   ( rom_sort  ),
    .rom_cs     ( rom_cs    ),
    .rom_ok     ( rom_ok    ),

    .pxl        ( pxl       )
);

endmodule
