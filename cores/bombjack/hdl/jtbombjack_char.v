/* SPDX-FileCopyrightText: 2026 Chris Watson
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-11-2026 */

module jtbombjack_char(
    input             rst,
    input             clk,
    input             pxl_cen,
    input      [ 8:0] hdump,
    input      [ 8:0] vdump,
    input             flip,

    output     [10:1] vrd_addr,
    input      [15:0] vrd_data,

    output     [14:2] rom_addr,
    input      [31:0] rom_data,
    input             rom_ok,

    output     [ 6:0] pxl
);

wire [ 9:0] code;

assign code     = { vrd_data[13:12], vrd_data[7:0] };

jtframe_tilemap #(
    .SIZE         ( 8      ),
    .VA           ( 10     ),
    .CW           ( 10     ),
    .PW           ( 7      ),
    .BPP          ( 3      ),
    .XOR_HFLIP    ( 1      ),
    .HDUMP_OFFSET ( 9'h1f8 )
) u_tilemap(
    .rst       ( rst            ),
    .clk       ( clk            ),
    .pxl_cen   ( pxl_cen        ),
    .vdump     ( vdump          ),
    .hdump     ( hdump          ),
    .blankn    ( 1'b1           ),
    .flip      ( flip           ),
    .vram_addr ( vrd_addr       ),
    .code      ( code           ),
    .pal       ( vrd_data[11:8] ),
    .hflip     ( vrd_data[14]   ),
    .vflip     ( vrd_data[15]   ),
    .rom_addr  ( rom_addr       ),
    .rom_data  ( rom_data[23:0] ),
    .rom_cs    (                ),
    .rom_ok    ( rom_ok         ),
    .pxl       ( pxl            )
);

endmodule
