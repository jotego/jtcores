/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jthrdhd_game(
    `include "jtframe_game_ports.inc"
);

wire flip;
wire [15:0] main_cpu_addr;
wire [7:0] main_cpu_dout, sound_cmd, sound_reply;
wire [16:1] gfx_addr;
wire gfx_cs;

assign dip_flip       = flip;
assign debug_view     = main_cpu_addr[15:8];
assign workram_addr   = main_cpu_addr[12:0];
assign workram_din    = main_cpu_dout;
assign spriteram_addr = main_cpu_addr[12:0];
assign spriteram_din  = main_cpu_dout;
assign paletteram_addr = main_cpu_addr[8:0];
assign paletteram_din  = main_cpu_dout;
assign gfx_lo_addr     = gfx_addr;
assign gfx_hi_addr     = gfx_addr;
assign gfx_lo_cs       = gfx_cs;
assign gfx_hi_cs       = gfx_cs;

`ifdef NOMAIN
assign main_cpu_addr = 0;
assign main_cpu_dout = 0;
assign main_addr     = 0;
assign main_cs       = 0;
assign workram_we    = 0;
assign spriteram_we  = 0;
assign paletteram_we = 0;
assign sound_cmd     = 0;

jthrdhd_scene_mmr #(
    .SIMFILE ( "mmr.bin" )
) u_scene_mmr(
    .rst        ( rst   ),
    .clk        ( clk   ),
    .cs         ( 1'b0  ),
    .addr       ( 2'd0  ),
    .rnw        ( 1'b1  ),
    .din        ( 8'd0  ),
    .flip       ( flip  ),
    .ioctl_addr ( 2'd0  ),
    .ioctl_din  (       ),
    .debug_bus  ( 8'd0  ),
    .st_dout    (       )
);
`else
reg bootleg = 1'b0;
always @(posedge clk) begin
    if (header && prog_we && ioctl_addr == 0) bootleg <= prog_data[0];
end

jthrdhd_main u_main(
    .rst          ( rst                             ),
    .clk          ( clk                             ),
    .cen          ( cen_main                        ),
    .vblank       ( ~LVBL                           ),
    .run          ( dip_pause                       ),
    .bootleg      ( bootleg                         ),
    .p1           ( {coin[0], cab_1p[0], joystick1} ),
    .p2           ( {coin[1], cab_1p[1], joystick2} ),
    .dipsw        ( dipsw[15:0]                     ),
    .flip         ( flip                            ),
    .sound_cmd    ( sound_cmd                       ),
    .sound_reply  ( sound_reply                     ),
    .main_addr    ( main_addr                       ),
    .main_cs      ( main_cs                         ),
    .main_ok      ( main_ok                         ),
    .main_data    ( main_data                       ),
    .cpu_addr     ( main_cpu_addr                   ),
    .cpu_dout     ( main_cpu_dout                   ),
    .work_we      ( workram_we                      ),
    .sprite_we    ( spriteram_we                    ),
    .palette_we   ( paletteram_we                   ),
    .work_data    ( workram_dout                    ),
    .sprite_data  ( spriteram_dout                  ),
    .palette_data ( paletteram_dout                 )
);
`endif

`ifdef NOSOUND
assign sound_reply   = 0;
assign sndrom_addr   = 0;
assign sndrom_cs     = 0;
assign soundram_addr = 0;
assign soundram_din  = 0;
assign soundram_we   = 0;
assign pcm_addr      = 0;
assign pcm_cs        = 0;
assign snd           = 0;
assign sample        = 0;
`else
jthrdhd_snd u_sound(
    .rst         ( rst           ),
    .clk         ( clk           ),
    .cen6        ( cen_main      ),
    .cen_sound   ( cen_sound     ),
    .cen_ay      ( cen_ay        ),
    .cen_pcm     ( cen_pcm       ),
    .run         ( dip_pause     ),
    .snd_en      ( snd_en        ),
    .sound_cmd   ( sound_cmd     ),
    .sound_reply ( sound_reply   ),
    .rom_addr    ( sndrom_addr   ),
    .rom_cs      ( sndrom_cs     ),
    .rom_ok      ( sndrom_ok     ),
    .rom_data    ( sndrom_data   ),
    .ram_addr    ( soundram_addr ),
    .ram_din     ( soundram_din  ),
    .ram_we      ( soundram_we   ),
    .ram_data    ( soundram_dout ),
    .pcm_addr    ( pcm_addr      ),
    .pcm_cs      ( pcm_cs        ),
    .pcm_ok      ( pcm_ok        ),
    .pcm_data    ( pcm_data      ),
    .snd         ( snd           ),
    .sample      ( sample        )
);
`endif

jthrdhd_video u_video(
    .rst          ( rst                        ),
    .clk          ( clk                        ),
    .pxl_cen      ( pxl_cen                    ),
    .flip         ( flip                       ),
    .LHBL         ( LHBL                       ),
    .LVBL         ( LVBL                       ),
    .HS           ( HS                         ),
    .VS           ( VS                         ),
    .red          ( red                        ),
    .green        ( green                      ),
    .blue         ( blue                       ),
    .sprite_addr  ( spritevid_addr             ),
    .sprite_data  ( spriteram2spritevid_data   ),
    .palette_addr ( palettevid_addr            ),
    .palette_data ( paletteram2palettevid_data ),
    .gfx_addr     ( gfx_addr                   ),
    .gfx_cs       ( gfx_cs                     ),
    .gfx_lo_ok    ( gfx_lo_ok                  ),
    .gfx_hi_ok    ( gfx_hi_ok                  ),
    .gfx_lo_data  ( gfx_lo_data                ),
    .gfx_hi_data  ( gfx_hi_data                )
);

endmodule
