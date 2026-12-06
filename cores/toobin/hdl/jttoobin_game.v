/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 02-12-2026 */

module jttoobin_game(
    `include "jtframe_game_ports.inc"
);

wire [ 9:0] h, hscroll;
wire [ 8:0] v, vscroll;
wire [ 4:0] intensity;
wire [ 2:0] fc, ipln;
wire [ 1:0] dsn;
wire [15:0] cpu_din;
wire [23:1] board_addr;
wire [17:1] pf_rom_addr;
wire        board_rst, vscroll_hold, irq_sample, video_slot;
wire        asn, rnw, dtackn, pf_rom_cs;
reg         cpu_cen;
wire [ 7:0] sound_command, sound_reply;
wire        sound_write, sound_read, sound_reset, sound_busy, sound_irq;
wire        test_n = dip_test & dipsw[12];

assign cpu_addr = board_addr[14:1];
assign main_addr = board_addr[18:1];
assign tile_a_addr = pf_rom_addr;
assign tile_b_addr = pf_rom_addr;
assign tile_a_cs   = pf_rom_cs;
assign tile_b_cs   = pf_rom_cs;

assign obj_a_addr = 0;
assign obj_b_addr = 0;
assign obj_a_cs   = 0;
assign obj_b_cs   = 0;
assign dip_flip   = 0;
assign debug_view = {board_rst, dtackn, asn, rnw, 1'b0, ipln};
assign ioctl_din  = 0;

always @(posedge clk) begin
    if (rst) cpu_cen <= 0;
    else if (pxl_cen) cpu_cen <= !cpu_cen;
end

reg cpu_tick;
always @(posedge clk) cpu_tick <= !rst && pxl_cen && cpu_cen;

jttoobin_sync u_sync(
    .rst        ( rst        ),
    .clk        ( clk        ),
    .pxl_cen    ( pxl_cen    ),
    .h          ( h          ),
    .v          ( v          ),
    .lhbl       ( LHBL       ),
    .lvbl       ( LVBL       ),
    .hs         ( HS         ),
    .vs         ( VS         ),
    .irq_sample ( irq_sample ),
    .video_slot ( video_slot )
);

jttoobin_cpu u_cpu(
    .rst     ( board_rst  ),
    .clk     ( clk        ),
    .cpu_cen ( cpu_tick   ),
    .run     ( dip_pause  ),
    .ipln    ( ipln       ),
    .din     ( cpu_din    ),
    .dtackn  ( dtackn     ),
    .addr    ( board_addr ),
    .dout    ( cpu_dout   ),
    .fc      ( fc         ),
    .dsn     ( dsn        ),
    .rnw     ( rnw        ),
    .asn     ( asn        )
);

jttoobin_main u_main(
    .rst           ( rst            ),
    .clk           ( clk            ),
    .cpu_cen       ( cpu_tick       ),
    .run           ( dip_pause      ),
    .video_slot    ( video_slot     ),
    .irq_sample    ( irq_sample     ),
    .v             ( v              ),
    .lhbl          ( LHBL           ),
    .lvbl          ( LVBL           ),
    .vs            ( VS             ),
    .cpu_addr      ( board_addr     ),
    .cpu_dout      ( cpu_dout       ),
    .dsn           ( dsn            ),
    .asn           ( asn            ),
    .rnw           ( rnw            ),
    .fc            ( fc             ),
    .cpu_din       ( cpu_din        ),
    .dtackn        ( dtackn         ),
    .ipln          ( ipln           ),
    .board_rst     ( board_rst      ),
    .main_cs       ( main_cs        ),
    .main_data     ( main_data      ),
    .main_ok       ( main_ok        ),
    .ram_we        ( ram_we         ),
    .ram_dout      ( ram_dout       ),
    .pf_we         ( pf_we          ),
    .pf_dout       ( pf_dout        ),
    .anmo_we       ( anmo_we        ),
    .anmo_dout     ( anmo_dout      ),
    .pal_we        ( pal_we         ),
    .pal_dout      ( pal_dout       ),
    .nvram_we      ( nvram_we       ),
    .nvram_dout    ( nvram_dout     ),
    .paddle1       ( joystick1[8:4] ),
    .paddle2       ( joystick2[8:4] ),
    .start         ( cab_1p[1:0]    ),
    .service       ( service        ),
    .test_dip      ( test_n         ),
    .hscroll       ( hscroll        ),
    .vscroll       ( vscroll        ),
    .vscroll_hold  ( vscroll_hold   ),
    .slip          (                ),
    .intensity     ( intensity      ),
    .sound_command ( sound_command  ),
    .sound_write   ( sound_write    ),
    .sound_read    ( sound_read     ),
    .sound_reset   ( sound_reset    ),
    .sound_reply   ( sound_reply    ),
    .sound_busy    ( sound_busy     ),
    .sound_irq     ( sound_irq      )
);

jttoobin_sound u_sound(
    .rst             ( board_rst         ),
    .clk             ( clk               ),
    .run             ( dip_pause         ),
    .snd_en          ( snd_en[1:0]       ),
    .coin            ( coin              ),
    .test_n          ( service && test_n ),
    .command_data    ( sound_command     ),
    .command_write   ( sound_write       ),
    .reply_read      ( sound_read        ),
    .sound_reset     ( sound_reset       ),
    .reply_data      ( sound_reply       ),
    .command_pending ( sound_busy        ),
    .reply_pending   ( sound_irq         ),
    .rom_addr        ( snd_addr          ),
    .rom_cs          ( snd_cs            ),
    .rom_data        ( snd_data          ),
    .rom_ok          ( snd_ok            ),
    .snd             ( snd               ),
    .sample          ( sample            )
);

jttoobin_video u_video(
    .rst          ( rst          ),
    .clk          ( clk          ),
    .pxl_cen      ( pxl_cen      ),
    .h            ( h            ),
    .v            ( v            ),
    .hscroll      ( hscroll      ),
    .vscroll      ( vscroll      ),
    .vscroll_hold ( vscroll_hold ),
    .intensity    ( intensity    ),
    .pfrd_addr    ( pfrd_addr    ),
    .pfrd_dout    ( pfrd_dout    ),
    .pf_rom_addr  ( pf_rom_addr  ),
    .pf_rom_cs    ( pf_rom_cs    ),
    .tile_a_data  ( tile_a_data  ),
    .tile_b_data  ( tile_b_data  ),
    .tile_a_ok    ( tile_a_ok    ),
    .tile_b_ok    ( tile_b_ok    ),
    .anmord_addr  ( anmord_addr  ),
    .anmord_dout  ( anmord_dout  ),
    .char_addr    ( char_addr    ),
    .char_cs      ( char_cs      ),
    .char_data    ( char_data    ),
    .char_ok      ( char_ok      ),
    .palrd_addr   ( palrd_addr   ),
    .palrd_dout   ( palrd_dout   ),
    .red          ( red          ),
    .green        ( green        ),
    .blue         ( blue         )
);

endmodule
