/* SPDX-FileCopyrightText: 2026 Chris Watson
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-11-2026 */

module jtbombjack_game(
    `include "jtframe_game_ports.inc" // see $JTFRAME/hdl/inc/jtframe_game_ports.inc
);

wire [4:0] bgsel;
wire [3:0] objlo, objhi;
wire [8:0] hdump;
wire       flip, main_flip, latch_we;

assign flip       = main_flip ^ ~dip_flip;
assign debug_view = { 3'd0, bgsel };

jtbombjack_main u_main(
    .rst        ( rst             ),
    .clk        ( clk             ),
    .cen_4      ( cen_4           ),
    .lvbl       ( LVBL            ),
    .hdump      ( hdump           ),
    .dip_pause  ( dip_pause       ),

    .cab_1p     ( cab_1p[1:0]     ),
    .coin       ( coin[1:0]       ),
    .joystick1  ( joystick1       ),
    .joystick2  ( joystick2       ),
    .dipsw      ( dipsw[15:0]     ),

    .main_addr  ( main_addr       ),
    .cpu_dout   ( cpu_dout        ),
    .rom_cs     ( main_cs         ),
    .rom_data   ( main_data       ),
    .rom_ok     ( main_ok         ),

    .ram_we     ( ram_we          ),
    .ram_dout   ( ram_dout        ),
    .vram_we    ( vram_we         ),
    .vram_dout  ( vram_dout       ),
    .oram_we    ( oram_we         ),
    .oram_dout  ( oram_dout       ),
    .pal_we     ( pal_we          ),
    .pal_dout   ( pal_dout        ),

    .objlo      ( objlo           ),
    .objhi      ( objhi           ),
    .bgsel      ( bgsel           ),
    .flip       ( main_flip       ),
    .latch_we   ( latch_we        ),
    .ioctl_addr ( ioctl_addr[1:0] ),
    .ioctl_din  ( ioctl_din       )
);

jtbombjack_video u_video(
    .rst       ( rst       ),
    .clk       ( clk       ),
    .pxl_cen   ( pxl_cen   ),
    .HS        ( HS        ),
    .VS        ( VS        ),
    .LHBL      ( LHBL      ),
    .LVBL      ( LVBL      ),
    .flip      ( flip      ),
    .flip_fix  ( dipsw[16] ),
    .objlo     ( objlo     ),
    .objhi     ( objhi     ),
    .bgsel     ( bgsel     ),

    .vrd_addr  ( vrd_addr  ),
    .vrd_data  ( vrd_data  ),
    .ord_addr  ( ord_addr  ),
    .ord_data  ( ord_data  ),
    .prd_addr  ( prd_addr  ),
    .prd_data  ( prd_data  ),
    .map_addr  ( map_addr  ),
    .map_data  ( map_data  ),

    .char_addr ( char_addr ),
    .char_data ( char_data ),
    .char_ok   ( char_ok   ),
    .scr_addr  ( scr_addr  ),
    .scr_data  ( scr_data  ),
    .scr_ok    ( scr_ok    ),
    .obj_addr  ( obj_addr  ),
    .obj_cs    ( obj_cs    ),
    .obj_data  ( obj_data  ),
    .obj_ok    ( obj_ok    ),

    .hdump     ( hdump     ),
    .red       ( red       ),
    .green     ( green     ),
    .blue      ( blue      ),
    .gfx_en    ( gfx_en    )
);

jtbombjack_sound u_sound(
    .rst       ( rst      ),
    .clk       ( clk      ),
    .cen_3     ( cen_3    ),
    .psg_cen   ( psg_cen  ),
    .VS        ( VS       ),
    .latch_we  ( latch_we ),
    .main_dout ( cpu_dout ),
    .rom_addr  ( snd_addr ),
    .rom_cs    ( snd_cs   ),
    .rom_data  ( snd_data ),
    .rom_ok    ( snd_ok   ),
    .psg0      ( psg0     ),
    .psg1      ( psg1     ),
    .psg2      ( psg2     )
);

endmodule
