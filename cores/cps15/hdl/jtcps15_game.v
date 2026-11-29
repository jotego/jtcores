/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 26-9-2020 */

module jtcps15_game(
    `include "jtframe_game_ports.inc" // see $JTFRAME/hdl/inc/jtframe_game_ports.inc
);

wire        main_ram_cs, main_vram_cs, vram_dma_cs;
wire [17:1] cpu_addr;
wire [15:0] main_ram_data, main_dout, mmr_dout;
wire        main_ram_ok;
wire        ppu1_cs, ppu2_cs, ppu_rstn;
// Video RAM interface
wire [15:0] vram_dma_data;
wire        vram_dma_ok;
wire        cpu_speed;

wire        main_rnw, busreq, busack;
wire [ 7:0] dipsw_a, dipsw_b, dipsw_c;

wire [ 8:0] hdump;
wire [ 8:0] vdump, vrender;

wire        cfg_we;
wire [ 7:0] cfg_data;
wire        charger, video_flip;

// QSound - Decode keys
wire        kabuki_we, kabuki_en;

// M68k - Sound subsystem communication
wire [ 7:0] main2qs_din;
wire [23:1] main2qs_addr;
wire        main2qs_cs, main_busakn, main_waitn;

// EEPROM
wire        sclk, sdi, sdo, scs;

assign { dipsw_c, dipsw_b, dipsw_a } = ~24'd0;

wire [ 1:0] dsn;
wire        cen16, cen12, cen8, cen10b;
wire        cpu_cen, cpu_cenb;
wire        turbo;

`ifdef CPS1_SAVESTATE
wire ss_sound_reset = qsnd_rst;
`include "jtcps1_savestate_bus.vh"
wire [13:0] ss_sound_offset = ss_word_addr[13:0] - SOUND_START[13:0];
`endif

`include "turbo.vh"

assign debug_view = 0;
`ifdef CPS1_SAVESTATE
assign {ram_we, ram_din, ram_dsn} = ss_work_req ? {ss_word_wr, ss_word_din, 2'b00} :
                                                              {~main_rnw, main_dout, dsn};
`else
assign {ram_we, ram_din, ram_dsn} = {~main_rnw, main_dout, dsn};
`endif

// CPU clock enable signals come from 48MHz domain
/* verilator lint_off PINMISSING */
jtframe_cen48 u_cen48(
    .clk        ( clk48         ),
    .cen16      ( cen16         ),
    .cen12      ( cen12         ),
    .cen8       ( cen8          ),
    .cen6       (               ),
    .cen4       (               ),
    .cen4_12    (               ),
    .cen3       (               ),
    .cen3q      (               ),
    .cen1p5     (               ),
    // 180 shifted signals
    .cen12b     (               ),
    .cen6b      (               ),
    .cen3b      (               ),
    .cen3qb     (               ),
    .cen1p5b    (               )
);

localparam REGSIZE=24;

// Turbo speed disables DMA
wire busreq_cpu = busreq & ~turbo;
wire busack_cpu;
assign busack = busack_cpu | turbo;

jtcps1_main u_main(
`ifdef CPS1_SAVESTATE
    .ss_park      ( ss_main_park48  ),
    .ss_resume    ( ss_resume48     ),
    .ss_entered   ( ss_main_entered48 ),
    .ss_parked    ( ss_main_parked48 ),
    .ss_addr      ( ss_word_addr[2:0] ),
    .ss_wr        ( ss_slow_req && ss_main_regs && ss_word_wr ),
    .ss_din       ( ss_word_din     ),
    .ss_dout      ( ss_main_data    ),
`endif
    .rst        ( rst               ),
    .clk        ( clk48             ),
    .cen10      ( cpu_cen           ),
    .cen10b     ( cpu_cenb          ),
    .cpu_cen    (                   ),
    .turbo      ( 1'b1              ),  // 12MHz CPU
    // Timing
    .V          ( vdump             ),
    .LVBL       ( LVBL              ),
    .LHBL       ( LHBL              ),
    // PPU
    .ppu1_cs    ( ppu1_cs           ),
    .ppu2_cs    ( ppu2_cs           ),
    .ppu_rstn   ( ppu_rstn          ),
    .mmr_dout   ( mmr_dout          ),
    // Sound
    .main2qs_din ( main2qs_din      ),
    .main2qs_addr( main2qs_addr     ),
    .main2qs_cs  ( main2qs_cs       ),
    .main2qs_busakn( main_busakn    ),
    .main2qs_waitn( main_waitn      ),
    .UDSWn      ( dsn[1]            ),
    .LDSWn      ( dsn[0]            ),
    // cabinet I/O
    // Cabinet input
    .charger     ( charger          ),
    .cab_1p      ( cab_1p           ),
    .coin        ( coin             ),
    .joystick1   ( joystick1        ),
    .joystick2   ( joystick2        ),
    .joystick3   ( joystick3        ),
    .joystick4   ( joystick4        ),
    .dial_x      ( 2'd0             ),
    .dial_y      ( 2'd0             ),
    .service     ( service          ),
    .tilt        ( 1'b1             ),
    // BUS sharing
    .busreq      ( busreq_cpu       ),
    .busack      ( busack_cpu       ),
    .RnW         ( main_rnw         ),
    // RAM/VRAM access
    .addr        ( cpu_addr         ),
    .cpu_dout    ( main_dout        ),
    .ram_cs      ( main_ram_cs      ),
    .vram_cs     ( main_vram_cs     ),
    .ram_data    ( main_ram_data    ),
    .ram_ok      ( main_ram_ok      ),
    // ROM access
    .rom_cs      ( main_cs          ),
    .rom_addr    ( main_addr        ),
    .rom_data    ( main_data        ),
    .rom_ok      ( main_ok          ),
    // DIP switches
    .dip_pause   ( dip_pause        ),
    .dip_test    ( dip_test         ),
    .dipsw_a     ( dipsw_a          ),
    .dipsw_b     ( dipsw_b          ),
    .dipsw_c     ( dipsw_c          ),
    // EEPROM
    .eeprom_sclk ( sclk             ),
    .eeprom_sdi  ( sdi              ),
    .eeprom_sdo  ( sdo              ),
    .eeprom_scs  ( scs              ),
    // Unused -stuff from CPS1
    .snd_latch0  (                  ),
    .snd_latch1  (                  ),
    .joymode     ( 2'd0             ),
    .pang3       ( 1'b0             )
);

reg rst_video;

always @(posedge clk) begin
    rst_video <= rst96;
end

assign dip_flip = ~video_flip;

jtcps1_video #(REGSIZE) u_video(
`ifdef CPS1_SAVESTATE
    .ss_hold        ( ss_hold        ),
    .ss_idle        ( ss_video_idle  ),
    .ss_cache_req   ( ss_word_req && ss_cache_sel ),
    .ss_cache_wr    ( ss_local_wr    ),
    .ss_cache_sel   ( ss_cache_bank  ),
    .ss_mmr_wr      ( ss_local_wr && ss_mmr_regs ),
    .ss_dma_wr      ( ss_local_wr && ss_dma_regs ),
    .ss_addr        ( ss_word_addr[11:0] ),
    .ss_din         ( ss_word_din    ),
    .ss_cache_dout  ( ss_cache_data  ),
    .ss_mmr_dout    ( ss_mmr_data    ),
    .ss_dma_dout    ( ss_dma_data    ),
`endif
    .rst            ( rst_video     ),
    .clk            ( clk           ),
    .clk_cpu        ( clk48         ),
    .pxl2_cen       ( pxl2_cen      ),
    .pxl_cen        ( pxl_cen       ),

    .hdump          ( hdump         ),
    .vdump          ( vdump         ),
    .vrender        ( vrender       ),
    .gfx_en         ( gfx_en        ),
    .cpu_speed      ( cpu_speed     ),
    .charger        ( charger       ),
    .kabuki_en      ( kabuki_en     ),
    .raster         (               ),

    // CPU interface
    .ppu_rstn       ( ppu_rstn      ),
    .ppu1_cs        ( ppu1_cs       ),
    .ppu2_cs        ( ppu2_cs       ),
    .addr           ( cpu_addr[12:1]),
    .dsn            ( dsn           ),      // data select, active low
    .cpu_dout       ( main_dout     ),
    .mmr_dout       ( mmr_dout      ),
    // BUS sharing
    .busreq         ( busreq        ),
    .busack         ( busack        ),

    // Video signal
    .HS             ( HS            ),
    .VS             ( VS            ),
    .LHBL           ( LHBL          ),
    .LVBL           ( LVBL          ),
    .red            ( red           ),
    .green          ( green         ),
    .blue           ( blue          ),
    .flip           ( video_flip    ),

    // CPS-B Registers
    .cfg_we         ( cfg_we        ),
    .cfg_data       ( cfg_data      ),

    // Extra inputs read through the C-Board
    .cab_1p   ( cab_1p  ),
    .coin     ( coin    ),
    .joystick1      ( joystick1     ),
    .joystick2      ( joystick2     ),
    .joystick3      ( joystick3     ),
    .joystick4      ( joystick4     ),

    // Video RAM interface
    .vram_dma_addr  ( vram_addr     ),
    .vram_dma_data  ( vram_dma_data ),
    .vram_dma_ok    ( vram_dma_ok   ),
    .vram_dma_cs    ( vram_dma_cs   ),

    // GFX ROM interface
    .rom1_addr      ( scr_addr      ),
    .rom1_data      ( scr_data      ),
    .rom1_cs        ( scr_cs        ),
    .rom1_ok        ( scr_ok        ),
    .rom0_addr      ( obj_addr      ),
    .rom0_bank      (               ),
    .rom0_data      ( obj_data      ),
    .rom0_cs        (               ),
    .rom0_ok        ( obj_ok        ),

    .debug_bus      ( debug_bus     ),
    // unused
    .star0_addr     (               ),
    .star0_data     ( 32'd0         ),
    .star0_cs       (               ),
    .star0_ok       ( 1'd0          ),
    .star1_addr     (               ),
    .star1_data     ( 32'd0         ),
    .star1_cs       (               ),
    .star1_ok       ( 1'd0          ),
    .watch_vram_cs  ( 1'd0          ),
    .watch          (               )
);

wire [7:0] snd_prog_data = prom_we ? prog_data[7:0] : cfg_data;

reg qsnd_rst;

always @(posedge clk48, posedge rst96) begin
    if( rst96 )
        qsnd_rst <= 1;
    else
        qsnd_rst <= 0;
end

jtcps15_sound u_sound(
`ifdef CPS1_SAVESTATE
    .ss_park        ( ss_sound_park48 ),
    .ss_resume      ( ss_resume48     ),
    .ss_hold        ( ss_hold48       ),
    .ss_replay      ( ss_replay48     ),
    .ss_entered     ( ss_sound_entered48 ),
    .ss_parked      ( ss_sound_parked48 ),
    .ss_replay_done ( ss_replay_done48 ),
    .ss_req         ( ss_slow_req && ss_sound_sel ),
    .ss_wr          ( ss_word_wr      ),
    .ss_addr        ( ss_sound_offset ),
    .ss_din         ( ss_word_din     ),
    .ss_dout        ( ss_sound_data   ),
    .ss_hold96      ( ss_hold        ),
    .ss_dsp_req     ( ss_word_req && ss_dsp_sel ),
    .ss_dsp_wr      ( ss_word_wr      ),
    .ss_dsp_addr    ( ss_word_addr[11:0] ),
    .ss_dsp_dout    ( ss_dsp_data     ),
`endif
    .rst        ( qsnd_rst          ),
    .clk48      ( clk48             ),
    .clk96      ( clk               ),
    .cen8       ( cen8              ),
    .vol_up     ( 1'b0              ),
    .vol_down   ( 1'b0              ),
    // Decode keys
    .kabuki_we  ( kabuki_we         ),
    .kabuki_en  ( kabuki_en         ),

    // Interface with main CPU
    .main_addr  ( main2qs_addr      ),
    .main_dout  ( main_dout[7:0]    ),
    .main_din   ( main2qs_din       ),
    .main_ldswn ( dsn[0]            ),
    .main_buse_n( ~main2qs_cs       ),
    .main_busakn( main_busakn       ),
    .main_waitn ( main_waitn        ),

    // ROM
    .rom_addr   ( snd_addr          ),
    .rom_cs     ( snd_cs            ),
    .rom_data   ( snd_data          ),
    .rom_ok     ( snd_ok            ),

    // QSound sample ROM
    .qsnd_addr  ( qsnd_addr         ), // max 8 MB.
    .qsnd_cs    ( qsnd_cs           ),
    .qsnd_data  ( qsnd_data         ),
    .qsnd_ok    ( qsnd_ok           ),

    // ROM programming interface
    .prog_addr  ( prog_addr[12:0]   ),
    .prog_data  ( snd_prog_data     ),
    .prog_we    ( prom_we           ),

    // Sound output
    .qsnd_l     ( qsnd_l            ),
    .qsnd_r     ( qsnd_r            ),
    .volume     (                   )
);

jtcps1_romcfg u_romcfg(
    .clk        ( clk             ),
    .header     ( header          ),
    .prog_we    ( ioctl_wr        ),
    .prog_addr  ( ioctl_addr[5:0] ),
    .prog_data  ( ioctl_dout      ),
    .cfg_data   ( cfg_data        ),
    .cfg_we     ( cfg_we          ),
    .kabuki_we  ( kabuki_we       ),
    .key_we     (                 )
);

jtcps1_eeprom u_eeprom(
`ifdef CPS1_SAVESTATE
    .ss_req       ( ss_word_req && ss_ee_sel ),
    .ss_wr        ( ss_word_wr ),
    .ss_hold      ( ss_hold ),
    .ss_regs_wr   ( ss_local_wr && ss_ee_regs ),
    .ss_addr      ( ss_mem_addr[6:0] ),
    .ss_din       ( ss_word_din ),
    .ss_dout      ( ss_ee_data ),
    .ss_regs_dout ( ss_ee_regs_data ),
`endif
    .rst        ( rst96           ),
    .clk        ( clk             ),
    .sclk       ( sclk            ),
    .sdi        ( sdi             ),
    .sdo        ( sdo             ),
    .scs        ( scs             ),
    .ioctl_addr ( ioctl_addr[7:0] ),
    .ioctl_dout ( ioctl_dout      ),
    .ioctl_din  ( ioctl_din       ),
    .ioctl_wr   ( ioctl_wr        ),
    .ioctl_ram  ( ioctl_ram       )
);

jtcps1_ram u_ram(
`ifdef CPS1_SAVESTATE
    .ss_work_req  ( ss_work_req ),
    .ss_video_req ( ss_word_req && ss_vram_sel ),
    .ss_wr        ( ss_word_wr ),
    .ss_addr      ( ss_mem_addr ),
    .ss_din       ( ss_word_din ),
    .ss_work_dout ( ss_wram_data ),
    .ss_video_dout( ss_vram_data ),
    .ss_work_ack  ( ss_wram_ack ),
    .ss_video_ack ( ss_vram_ack ),
`endif
    .rst          ( rst96         ),
    .clk          ( clk           ),
    .clk_cpu      ( clk48         ),
    // 68000
    .main_ram_cs  ( main_ram_cs   ),
    .main_vram_cs ( main_vram_cs  ),
    .main_oram_cs ( 1'b0          ),
    .main_addr    ( cpu_addr      ),
    .main_rnw     ( main_rnw      ),
    .main_dout    ( main_dout     ),
    .main_dsn     ( dsn           ),
    .main_data    ( main_ram_data ),
    .main_ok      ( main_ram_ok   ),
    // DMA
    .dma_cs       ( vram_dma_cs   ),
    .dma_addr     ( vram_addr     ),
    .dma_data     ( vram_dma_data ),
    .dma_ok       ( vram_dma_ok   ),
    // SDRAM
    .ram_cs       ( ram_cs        ),
    .ram_addr     ( ram_addr      ),
    .ram_data     ( ram_data      ),
    .ram_ok       ( ram_ok        ),
    .vram_cs      ( vram_cs       ),
    .vram_data    ( vram_data     ),
    .vram_ok      ( vram_ok       )
);

endmodule
