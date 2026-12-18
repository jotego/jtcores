/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Pole Position / Pole Position II. Board and MAME CPU names in doc/cpu.md

module jtpole_game(
    `include "jtframe_game_ports.inc" // see $JTFRAME/hdl/inc/jtframe_game_ports.inc
);

wire [15:0] s1_addr, s1_dout, s1_din, s2_addr, s2_dout, s2_din, z_addr, stick;
wire [11:0] rvp;
wire [ 9:0] vhp;
wire [ 8:0] hdump, vdump;
wire [ 7:0] z_dout, z_din, n06_dout,
            st_main, st_sub, st_bus, st_video, st_snd;
wire [ 5:0] xsound, xson;
wire [ 3:0] s1_st, s2_st;
wire [ 1:0] n06_cs, n06_wr;
wire        s1_rd, s1_wr, s1_bw, s1_as, s1_ds, s1_wait,
            s2_rd, s2_wr, s2_bw, s2_as, s2_ds, s2_wait,
            z_cs, z_rnw, z_wait_n, chacl_we, chacl,
            resa, resb, iosel, clson, gear_show, spinner;
// configuration from the MRA header
wire        pp2, ic25;
reg  [ 7:0] dbg_mux, dbg_step;
wire [ 7:0] dbg_sel;
`ifndef JTFRAME_RELEASE
reg         dbg_b_l;
`endif

assign debug_view = dbg_mux;
assign dbg_sel    = debug_bus + dbg_step;

`ifndef JTFRAME_RELEASE
// player 2 button 1 steps debug_bus (doc/cpu.md)
always @(posedge clk) begin
    dbg_b_l <= joystick2[4];
end

always @(posedge clk) begin
    if( rst ) begin
        dbg_step <= 0;
    end else if( dbg_b_l && !joystick2[4] ) begin
        dbg_step <= dbg_step + 1'd1;
    end
end
`else
initial dbg_step = 0;
`endif

assign dip_flip   = 0;
`ifdef SIMSCENE // scenes match MAME's snapshots
assign gear_show  = 0;
`else
assign gear_show  = dipsw[22];
`endif
`ifdef SIMULATION // simulations steer with the D-pad unless POLE_STICK is set
    `ifdef POLE_STICK
    assign spinner = 0;
    `else
    assign spinner = 1;
    `endif
`else
assign spinner    = dipsw[21];  // Steering DIP switch: 1 Spinner, 0 Analog stick
`endif

always @* begin
    case( dbg_sel[7:5] )
        0: dbg_mux = st_main;
        1: dbg_mux = st_sub;
        2: dbg_mux = st_bus;
        3: dbg_mux = st_video;
        4: dbg_mux = st_snd;
        5: dbg_mux = { 6'd0, ic25, pp2 };
        default: dbg_mux = 0;
    endcase
end

jtpole_header u_header(
    .clk        ( clk       ),
    .header     ( header    ),
    .prog_we    ( prog_we   ),
    .prog_addr  ( prog_addr[2:0] ),
    .prog_data  ( prog_data ),

    .pp2        ( pp2       ),
    .ic25       ( ic25      )
);

jtpole_main u_main(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( pxl_cen   ),
    .hdump      ( hdump     ),
    .vdump      ( vdump     ),
    .lvbl       ( LVBL      ),
    .dip_pause  ( dip_pause ),
    // cabinet
    .joystick1  ( joystick1 ),
    .cab_1p     ( cab_1p    ),
    .coin       ( coin      ),
    .dial_x     ( dial_x    ),
    .triggers   ( joyana_t1 ),
    .joyana_r1  ( joyana_r1 ),
    .service    ( service   ),
    .dip_test   ( dip_test  ),
    .dipsw      ( dipsw[23:0]),
    // LS259 8E
    .resb       ( resb      ),
    .resa       ( resa      ),
    .iosel      ( iosel     ),
    .clson      ( clson     ),
    .chacl_we   ( chacl_we  ),
    // engine latches
    .xsound     ( xsound    ),
    .xson       ( xson      ),
    // 06XX to 52XX/54XX
    .n06_dout   ( n06_dout  ),
    .n06_cs     ( n06_cs    ),
    .n06_wr     ( n06_wr    ),
    // shared bus
    .z_addr     ( z_addr    ),
    .z_dout     ( z_dout    ),
    .z_cs       ( z_cs      ),
    .z_rnw      ( z_rnw     ),
    .z_din      ( z_din     ),
    .z_wait_n   ( z_wait_n  ),
    // ROM
    .rom_addr   ( main_addr ),
    .rom_cs     ( main_cs   ),
    .rom_ok     ( main_ok   ),
    .rom_data   ( main_data ),
    // NVRAM
    .nvram_addr ( nvram_addr),
    .nvram_din  ( nvram_din ),
    .nvram_we   ( nvram_we  ),
    .nvram_dout ( nvram_dout),
    // sound RAM
    .sndram_addr( sndram_addr ),
    .sndram_din ( sndram_din  ),
    .sndram_we  ( sndram_we   ),
    .sndram_dout( sndram_dout ),
    // MCU programs
    .mcu51_addr ( mcu51_addr),
    .mcu51_data ( mcu51_data),
    .mcu53_addr ( mcu53_addr),
    .mcu53_data ( mcu53_data),

    .debug_bus  ( dbg_sel   ),
    .st_dout    ( st_main   )
);

// DIP switch: the analogue stick sets the car heading (cfg/mame2mra.toml)
jtpole_stick u_stick(
    .clk        ( clk            ),
    .spinner    ( spinner        ),
    .ana_x      ( joyana_l1[7:0] ),
    .dout       ( stick          )
);

jtpole_sub u_sub(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl2_cen   ( pxl2_cen  ),
    .hdump      ( hdump     ),
    .lvbl       ( LVBL      ),
    .dip_pause  ( dip_pause ),
    .resa       ( resa      ),
    .resb       ( resb      ),
    .pp2        ( pp2       ),
    .ic25       ( ic25      ),
    .stick      ( stick     ),
    // sub1, Microprocessor B
    .rom1_addr  ( sub1_addr ),
    .rom1_cs    ( sub1_cs   ),
    .rom1_ok    ( sub1_ok   ),
    .rom1_data  ( sub1_data ),
    .s1_addr    ( s1_addr   ),
    .s1_dout    ( s1_dout   ),
    .s1_rd      ( s1_rd     ),
    .s1_wr      ( s1_wr     ),
    .s1_bw      ( s1_bw     ),
    .s1_as      ( s1_as     ),
    .s1_ds      ( s1_ds     ),
    .s1_st      ( s1_st     ),
    .s1_din     ( s1_din    ),
    .s1_wait    ( s1_wait   ),
    // sub2, Microprocessor A
    .rom2_addr  ( sub2_addr ),
    .rom2_cs    ( sub2_cs   ),
    .rom2_ok    ( sub2_ok   ),
    .rom2_data  ( sub2_data ),
    .s2_addr    ( s2_addr   ),
    .s2_dout    ( s2_dout   ),
    .s2_rd      ( s2_rd     ),
    .s2_wr      ( s2_wr     ),
    .s2_bw      ( s2_bw     ),
    .s2_as      ( s2_as     ),
    .s2_ds      ( s2_ds     ),
    .s2_st      ( s2_st     ),
    .s2_din     ( s2_din    ),
    .s2_wait    ( s2_wait   ),

    .debug_bus  ( dbg_sel   ),
    .st_dout    ( st_sub    )
);

jtpole_bus u_bus(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl2_cen   ( pxl2_cen  ),
    .pxl_cen    ( pxl_cen   ),
    .hdump      ( hdump     ),
    // sub1
    .s1_addr    ( s1_addr   ),
    .s1_dout    ( s1_dout   ),
    .s1_rd      ( s1_rd     ),
    .s1_wr      ( s1_wr     ),
    .s1_bw      ( s1_bw     ),
    .s1_as      ( s1_as     ),
    .s1_ds      ( s1_ds     ),
    .s1_st      ( s1_st     ),
    .s1_din     ( s1_din    ),
    .s1_wait    ( s1_wait   ),
    // sub2
    .s2_addr    ( s2_addr   ),
    .s2_dout    ( s2_dout   ),
    .s2_rd      ( s2_rd     ),
    .s2_wr      ( s2_wr     ),
    .s2_bw      ( s2_bw     ),
    .s2_as      ( s2_as     ),
    .s2_ds      ( s2_ds     ),
    .s2_st      ( s2_st     ),
    .s2_din     ( s2_din    ),
    .s2_wait    ( s2_wait   ),
    // Z80
    .z_addr     ( z_addr    ),
    .z_dout     ( z_dout    ),
    .z_cs       ( z_cs      ),
    .z_rnw      ( z_rnw     ),
    .z_din      ( z_din     ),
    .z_wait_n   ( z_wait_n  ),
    .chacl_we   ( chacl_we  ),
    // video RAMs, CPU port
    .oram_addr  ( oram_addr ),
    .oram_din   ( oram_din  ),
    .oram_we    ( oram_we   ),
    .oram_dout  ( oram_dout ),
    .rvram_addr ( rvram_addr),
    .rvram_din  ( rvram_din ),
    .rvram_we   ( rvram_we  ),
    .rvram_dout ( rvram_dout),
    .vvram_addr ( vvram_addr),
    .vvram_din  ( vvram_din ),
    .vvram_we   ( vvram_we  ),
    .vvram_dout ( vvram_dout),
    // video RAM decoder PROMs
    .vdec_addr  ( vdec_addr ),
    .vdec0_data ( vdec0_data),
    .vdec1_data ( vdec1_data),
    // video registers
    .vhp        ( vhp       ),
    .rvp        ( rvp       ),
    .chacl      ( chacl     ),
    .ioctl_addr ( ioctl_addr[2:0] ),
    .ioctl_din  ( ioctl_din ),

    .debug_bus  ( dbg_sel   ),
    .st_dout    ( st_bus    )
);

`ifdef SIMSCENE
/* verilator tracing_on */
`endif
jtpole_video u_video(
    .rst         ( rst            ),
    .clk         ( clk            ),
    .pxl_cen     ( pxl_cen        ),
    .hdump       ( hdump          ),
    .vdump       ( vdump          ),
    .LHBL        ( LHBL           ),
    .LVBL        ( LVBL           ),
    .HS          ( HS             ),
    .VS          ( VS             ),
    // registers
    .vhp         ( vhp            ),
    .rvp         ( rvp            ),
    .chacl       ( chacl          ),
    .gear_show   ( gear_show      ),
    .gear_hi     ( ~joystick1[6]  ),
    // video RAMs, video port
    .ov_addr     ( ov_addr        ),
    .ov_data     ( oram2ov_data   ),
    .rav_addr    ( rav_addr       ),
    .rav_data    ( rvram2rav_data ),
    .vv_addr     ( vv_addr        ),
    .vv_data     ( vvram2vv_data  ),
    // ROMs
    .alpha_addr  ( alpha_addr     ),
    .alpha_cs    ( alpha_cs       ),
    .alpha_ok    ( alpha_ok       ),
    .alpha_data  ( alpha_data     ),
    .view_addr   ( view_addr      ),
    .view_cs     ( view_cs        ),
    .view_ok     ( view_ok        ),
    .view_data   ( view_data      ),
    .road0_addr  ( road0_addr     ),
    .road0_cs    ( road0_cs       ),
    .road0_ok    ( road0_ok       ),
    .road0_data  ( road0_data     ),
    .road1_addr  ( road1_addr     ),
    .road1_cs    ( road1_cs       ),
    .road1_ok    ( road1_ok       ),
    .road1_data  ( road1_data     ),
    .road2_addr  ( road2_addr     ),
    .road2_cs    ( road2_cs       ),
    .road2_ok    ( road2_ok       ),
    .road2_data  ( road2_data     ),
    .obj_addr    ( obj_addr       ),
    .obj_data    ( obj_data       ),
    .objbig_addr ( objbig_addr    ),
    .objbig_data ( objbig_data    ),
    .zoom_addr   ( zoom_addr      ),
    .zoom_data   ( zoom_data      ),
    // PROMs
    .pal_addr    ( pal_addr       ),
    .rpal_data   ( rpal_data      ),
    .gpal_data   ( gpal_data      ),
    .bpal_data   ( bpal_data      ),
    .apal_addr   ( apal_addr      ),
    .apal_data   ( apal_data      ),
    .vpal_addr   ( vpal_addr      ),
    .vpal_data   ( vpal_data      ),
    .vpos_addr   ( vpos_addr      ),
    .vpos0_data  ( vpos0_data     ),
    .vpos1_data  ( vpos1_data     ),
    .vpos2_data  ( vpos2_data     ),
    .rdpal_addr  ( rdpal_addr     ),
    .rdpal_data  ( rdpal_data     ),
    .opal_addr   ( opal_addr      ),
    .opal_data   ( opal_data      ),

    .red         ( red            ),
    .green       ( green          ),
    .blue        ( blue           ),
    .gfx_en      ( gfx_en         ),
    .debug_bus   ( dbg_sel        ),
    .st_dout     ( st_video       )
);
`ifdef SIMSCENE
/* verilator tracing_off */
`endif

jtpole_sound u_sound(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( pxl_cen   ),
    .hdump      ( hdump     ),
    .dip_pause  ( dip_pause ),
    .clson      ( clson     ),
    .iosel      ( iosel     ),
    // engine latches
    .xsound     ( xsound    ),
    .xson       ( xson      ),
    // 06XX to 52XX/54XX
    .n06_dout   ( n06_dout  ),
    .n06_cs     ( n06_cs    ),
    .n06_wr     ( n06_wr    ),
    // sound RAM, WSG scan port
    .scan_addr  ( scan_addr ),
    .scan_dout  ( scan_dout ),
    .scan_we    ( scan_we   ),
    .scan_din   ( sndram2scan_data ),
    .wave_addr  ( wave_addr ),
    .wave_data  ( wave_data ),
    // ROMs
    .eng_addr   ( eng_addr  ),
    .eng_cs     ( eng_cs    ),
    .eng_ok     ( eng_ok    ),
    .eng_data   ( eng_data  ),
    .pcm_addr   ( pcm_addr  ),
    .pcm_cs     ( pcm_cs    ),
    .pcm_ok     ( pcm_ok    ),
    .pcm_data   ( pcm_data  ),
    .mcu52_addr ( mcu52_addr),
    .mcu52_data ( mcu52_data),
    .mcu54_addr ( mcu54_addr),
    .mcu54_data ( mcu54_data),
    // audio
    .snd_l      ( snd_l     ),
    .snd_r      ( snd_r     ),

    .debug_bus  ( dbg_sel   ),
    .st_dout    ( st_snd    )
);

endmodule
