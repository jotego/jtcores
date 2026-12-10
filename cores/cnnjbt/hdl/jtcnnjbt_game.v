/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 09-12-2026 */

module jtcnnjbt_game(
    `include "jtframe_game_ports.inc"
);

wire [23:1] cpu_addr;
wire [15:0] cpu_dout, pf0_data, pf1_data, video_obj_data;
wire [ 1:0] cpu_dsn;
wire        cpu_rnw, pf0_cs, pf1_cs, pal_cs, objram_cs, obj_copy, obj_busy, snd_wr;
wire [ 8:0] vdump;
wire [ 9:0] video_obj_addr;
wire [22:2] sprite_addr;

assign main_addr   = cpu_addr[19:1];
assign work_addr   = cpu_addr[14:1];
assign work_din    = cpu_dout;
assign work_we     = work_cs && !cpu_rnw;
assign work_dsn    = cpu_dsn;
assign objcpu_addr = cpu_addr[10:1];
assign objcpu_dout = cpu_dout;
assign objcpu_we   = {2{objram_cs && !cpu_rnw}} & ~cpu_dsn;
assign palcpu_dout = cpu_dout;
assign obj_addr    = sprite_addr[20:2];
assign debug_view  = 8'd0;

`ifndef NOMAIN
jtcnnjbt_main u_main(
    .rst       ( rst                ),
    .clk       ( clk                ),
    .dip_pause ( dip_pause          ),
    .LHBL      ( LHBL               ),
    .LVBL      ( LVBL               ),
    .vdump     ( vdump              ),
    .joystick1 ( joystick1          ),
    .joystick2 ( joystick2          ),
    .start     ( cab_1p[1:0]        ),
    .coin      ( coin[1:0]          ),
    .service   ( service            ),
    .dipsw     ( dipsw[15:0]        ),
    .addr      ( cpu_addr           ),
    .dout      ( cpu_dout           ),
    .dsn       ( cpu_dsn            ),
    .rnw       ( cpu_rnw            ),
    .rom_cs    ( main_cs            ),
    .work_cs   ( work_cs            ),
    .rom_ok    ( main_ok            ),
    .work_ok   ( work_ok            ),
    .rom_data  ( main_data          ),
    .work_data ( work_data          ),
    .pf0_cs    ( pf0_cs             ),
    .pf1_cs    ( pf1_cs             ),
    .pal_cs    ( pal_cs             ),
    .obj_cs    ( objram_cs          ),
    .pf0_data  ( pf0_data           ),
    .pf1_data  ( pf1_data           ),
    .pal_data  ( pal2palcpu_data    ),
    .obj_data  ( objram2objcpu_data ),
    .obj_busy  ( obj_busy           ),
    .obj_copy  ( obj_copy           ),
    .snd_wr    ( snd_wr             )
);
`else
assign {main_cs, work_cs, pf0_cs, pf1_cs, pal_cs, objram_cs, obj_copy, snd_wr} = 0;
assign cpu_addr = 0;
assign cpu_dout = 0;
assign cpu_dsn  = 2'b11;
assign cpu_rnw  = 1'b1;
`endif

`ifndef NOSOUND
jtcnnjbt_snd u_snd(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .cen_z80    ( cen_z80       ),
    .cen_opm    ( cen_opm       ),
    .cen_oki    ( cen_oki       ),
    .latch_wr   ( snd_wr        ),
    .latch_data ( cpu_dout[7:0] ),
    .rom_addr   ( sndrom_addr   ),
    .rom_cs     ( sndrom_cs     ),
    .rom_data   ( sndrom_data   ),
    .rom_ok     ( sndrom_ok     ),
    .ram_addr   ( sndram_addr   ),
    .ram_din    ( sndram_din    ),
    .ram_dout   ( sndram_dout   ),
    .ram_we     ( sndram_we     ),
    .oki_addr   ( oki_addr      ),
    .oki_cs     ( oki_cs        ),
    .oki_data   ( oki_data      ),
    .oki_ok     ( oki_ok        ),
    .opm_l      ( opm_l         ),
    .opm_r      ( opm_r         ),
    .pcm        ( pcm           )
);
`else
assign {sndrom_cs, sndrom_addr, sndram_addr, sndram_din, sndram_we, oki_addr, oki_cs, opm_l, opm_r, pcm} = 0;
`endif

jtdeco_sprram u_sprram(
    .rst        ( rst            ),
    .clk        ( clk            ),
    .cen        ( 1'b1           ),
    .buffered   ( 1'b1           ),
    .start      ( obj_copy       ),
    .busy       ( obj_busy       ),
    .ram_addr   ( objram_addr    ),
    .ram_data   ( objram_dout    ),
    .video_addr ( video_obj_addr ),
    .video_data ( video_obj_data )
);

jtcninja_video #(
    .BOOTLEG ( 1 )
) u_video(
    .rst        ( rst            ),
    .clk        ( clk            ),
    .pxl2_cen   ( pxl2_cen       ),
    .pxl_cen    ( pxl_cen        ),
    .gfx_en     ( gfx_en         ),
    .flip       ( dip_flip       ),
    .dseal      ( 1'b0           ),
    .cbust      ( 1'b0           ),
    .vapor      ( 1'b0           ),
    .cbpri      ( 1'b0           ),
    .vprio0     ( 16'd0          ),
    .vprio1     ( 16'd0          ),
    .cpu_addr   ( cpu_addr[19:1] ),
    .cpu_dout   ( cpu_dout       ),
    .cpu_dsn    ( cpu_dsn        ),
    .cpu_rnw    ( cpu_rnw        ),
    .pf0_cs     ( pf0_cs         ),
    .pf1_cs     ( pf1_cs         ),
    .pf0_dout   ( pf0_data       ),
    .pf1_dout   ( pf1_data       ),
    .oram_addr  ( video_obj_addr ),
    .oram_dout  ( video_obj_data ),
    .pal_cs     ( pal_cs         ),
    .palrw_addr ( palcpu_addr    ),
    .palrw_we   ( palcpu_we      ),
    .pal_addr   ( pal_addr       ),
    .pal_dout   ( pal_dout       ),
    .vdump      ( vdump          ),
    .HS         ( HS             ),
    .VS         ( VS             ),
    .LHBL       ( LHBL           ),
    .LVBL       ( LVBL           ),
    .red        ( red            ),
    .green      ( green          ),
    .blue       ( blue           ),
    .char_cs    ( char_cs        ),
    .char_addr  ( char_addr      ),
    .char_data  ( ~char_data     ),
    .char_ok    ( char_ok        ),
    .scr1_cs    ( scr1_cs        ),
    .scr1_addr  ( scr1_addr      ),
    .scr1_data  ( ~scr1_data     ),
    .scr1_ok    ( scr1_ok        ),
    .scr2_cs    ( scr2_cs        ),
    .scr2_addr  ( scr2_addr      ),
    .scr2_data  ( ~scr2_data     ),
    .scr2_ok    ( scr2_ok        ),
    .scr3_cs    ( scr3_cs        ),
    .scr3_addr  ( scr3_addr      ),
    .scr3_data  ( ~scr3_data     ),
    .scr3_ok    ( scr3_ok        ),
    .obj_cs     ( obj_cs         ),
    .obj_addr   ( sprite_addr    ),
    .obj_data   ( obj_data       ),
    .obj_ok     ( obj_ok         ),
    .ioctl_addr ( 5'd0           ),
    .ioctl_din  (                ),
    .debug_bus  ( debug_bus      ),
    .st_dout    (                )
);

endmodule
