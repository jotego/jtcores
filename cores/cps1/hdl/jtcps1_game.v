/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-1-2020 */

module jtcps1_game(
    `include "jtframe_game_ports.inc" // see $JTFRAME/hdl/inc/jtframe_game_ports.inc
);

wire        main_ram_cs, main_vram_cs, vram_dma_cs;
wire [ 1:0] joymode;
wire [17:1] cpu_addr;
wire [15:0] main_ram_data, main_dout, mmr_dout;
wire        main_ram_ok;
wire        ppu1_cs, ppu2_cs, ppu_rstn;
// Video RAM interface
wire [15:0] vram_dma_data;
wire        vram_dma_ok;
wire        cpu_speed;

wire        main_rnw, busreq, busack;
wire [ 7:0] snd_latch0, snd_latch1;
wire [ 7:0] dipsw_a, dipsw_b, dipsw_c;

wire [ 8:0] hdump;
wire [ 8:0] vdump, vrender;

wire        cfg_we, pang3;
wire [ 7:0] cfg_data;

// EEPROM
wire        sclk, sdi, sdo, scs;

assign { dipsw_c, dipsw_b, dipsw_a } = dipsw[23:0];

wire [15:0] fave;
wire [ 1:0] dsn;
wire        cen10b;
wire        cpu_cen, cpu_cenb;
wire        charger;
wire        turbo, video_flip;

`ifdef CPS1_SAVESTATE
wire ss_sound_reset = rst_snd[3];
`include "jtcps1_savestate_bus.vh"
`endif

`include "turbo.vh"
// OKI filter by the OSD "PCB type" option (dipsw[24], 0 by default)
assign pcm_rcen     = dipsw[24] ? 2'b01 : 2'b10;
assign debug_view   = debug_bus[0] ? fave[7:0] : fave[15:8];
assign snd_addr[18:16] = 0;
assign star0_addr[22]  = 0;
assign star1_addr[22]  = 0;
`ifdef CPS1_SAVESTATE
assign {ram_we, ram_din, ram_dsn} = ss_work_req ? {ss_word_wr, ss_word_din, 2'b00} :
                                                              {~main_rnw, main_dout, dsn};
`else
assign {ram_we, ram_din, ram_dsn} = {~main_rnw, main_dout, dsn};
`endif

localparam REGSIZE=24;

// Turbo speed disables DMA
wire busreq_cpu = busreq & ~turbo;
wire busack_cpu;
assign busack = busack_cpu | turbo;
/* verilator tracing_on */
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
    .turbo      ( turbo             ),
    .joymode    ( joymode           ),
    .pang3      ( pang3             ),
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
    .snd_latch0 ( snd_latch0        ),
    .snd_latch1 ( snd_latch1        ),
    .UDSWn      ( dsn[1]            ),
    .LDSWn      ( dsn[0]            ),
    // cabinet I/O
    // Cabinet input
    .charger     ( charger          ),
    .cab_1p      ( cab_1p[1:0]      ),
    .coin        ( coin[1:0]        ),
    .joystick1   ( joystick1        ),
    .joystick2   ( joystick2        ),
    .dial_x      ( dial_x           ),
    .dial_y      ( dial_y           ),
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
    .fave        ( fave             )
);

reg rst_video;

always @(posedge clk) begin
    rst_video <= rst96;
end

assign dip_flip = video_flip;
/* verilator tracing_off */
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
    .kabuki_en      (               ),
    .raster         (               ),
    .watch          (               ),
    .watch_vram_cs  (               ),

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

    // EEPROM
    .sclk           ( sclk          ),
    .sdi            ( sdi           ),
    .sdo            ( sdo           ),
    .scs            ( scs           ),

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

    .star0_addr     ( star0_addr[21:2]),
    .star0_data     ( star0_data    ),
    .star0_ok       ( star0_ok      ),
    .star0_cs       ( star0_cs      ),

    .star1_addr     ( star1_addr[21:2]),
    .star1_data     ( star1_data    ),
    .star1_ok       ( star1_ok      ),
    .star1_cs       ( star1_cs      ),
    .debug_bus      ( debug_bus     )
);

`ifdef FAKE_LATCH
integer snd_frame_cnt=0;
reg [7:0] fake_latch0 = 8'h0, fake_latch1 = 8'h0;
assign snd_latch1 = fake_latch1;
assign snd_latch0 = fake_latch0;
localparam FAKE0=20;
localparam FAKE1=1000;
always @(negedge LVBL) begin
    snd_frame_cnt <= snd_frame_cnt+1;
    case( snd_frame_cnt )
        /* ffight
        FAKE0: fake_latch <= 8'hf0;
        FAKE0+5+2: fake_latch <= 8'hf7;
        FAKE0+5+4: fake_latch <= 8'hf2;
        FAKE0+5+6: fake_latch <= 8'h55;
        default: fake_latch <= 8'hff;
        */
        // Nemo
        //FAKE0: fake_latch <= 8'h2;
        //FAKE0+1: fake_latch <= 8'h2;
        //FAKE0+2: fake_latch <= 8'h0;
        // KOD
        FAKE0: fake_latch0 <= 8'h6;
        // Magic Sword
        //FAKE0: fake_latch <= 8'h1e;
        //FAKE1: fake_latch <= 8'h0;
        //FAKE1+1: fake_latch <= 8'h4;
        //FAKE1+2: fake_latch <= 8'h0;
        // SF2, Chun Li
        // FAKE0: begin
        //     fake_latch1 <= 8'h00;
        //     fake_latch0 <= 8'hf0;
        // end

        // FAKE0+10: begin
        //     fake_latch1 <= 8'h00;
        //     fake_latch0 <= 8'hff;
        // end
        // FAKE0+11: begin
        //     fake_latch1 <= 8'h00;
        //     fake_latch0 <= 8'hf7;
        // end
        // FAKE0+12: begin
        //     fake_latch1 <= 8'h00;
        //     fake_latch0 <= 8'hff;
        // end
        // FAKE0+13: begin
        //     fake_latch1 <= 8'h00;
        //     fake_latch0 <= 8'h06;
        // end
        // FAKE0+14: begin
        //     fake_latch1 <= 8'h00;
        //     fake_latch0 <= 8'hff;
        // end

        //default: fake_latch <= 8'hff;
    endcase
end
`endif

reg [3:0] rst_snd;
always @(posedge clk) begin
    rst_snd <= { rst_snd[2:0], rst };
end
/* verilator tracing_off */
jtcps1_sound u_sound(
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
    .ss_addr        ( ss_word_addr[11:0] ),
    .ss_din         ( ss_word_din     ),
    .ss_dout        ( ss_sound_data   ),
`endif
    .rst            ( rst_snd[3]    ),
    .clk            ( clk48         ),

    .dip_fxlevel    ( dip_fxlevel   ),
    // Interface with main CPU
    .snd_latch0     ( snd_latch0    ),
    .snd_latch1     ( snd_latch1    ),

    // ROM
    .rom_addr       ( snd_addr[15:0]),
    .rom_cs         ( snd_cs        ),
    .rom_data       ( snd_data      ),
    .rom_ok         ( snd_ok        ),

    // ADPCM ROM
    .adpcm_addr     ( pcm_addr      ),
    .adpcm_cs       ( pcm_cs        ),
    .adpcm_data     ( pcm_data      ),
    .adpcm_ok       ( pcm_ok        ),

    // Sound output
    .fm_l           ( fm_l          ),
    .fm_r           ( fm_r          ),
    .pcm            ( pcm           ),
    .debug_bus      ( debug_bus     )
);

/* verilator tracing_on */
jtcps1_romcfg u_romcfg(
    .clk        ( clk             ),
    .header     ( header          ),
    .prog_we    ( ioctl_wr        ),
    .prog_addr  ( ioctl_addr[5:0] ),
    .prog_data  ( ioctl_dout      ),
    .cfg_data   ( cfg_data        ),
    .cfg_we     ( cfg_we          ),
    .kabuki_we  (                 ),
    .key_we     (                 )
);

jtcps1_header u_header(
    .clk        ( clk             ),
    .header     ( header          ),
    .prog_we    ( ioctl_wr        ),
    .prog_addr  ( ioctl_addr[5:0] ),
    .prog_data  ( ioctl_dout      ),
    .joymode    ( joymode         ),
    .pang3      ( pang3           )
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
