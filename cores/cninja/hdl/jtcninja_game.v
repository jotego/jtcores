/*  This file is part of JTCORES.
    JTCORES program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    JTCORES program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with JTCORES.  If not, see <http://www.gnu.org/licenses/>.

    Author: Andrea Bogazzi
    Version: 0.1 (scaffold)
    Date: 2026

    SCAFFOLD -- Data East DECO 16-bit (cninja.cpp), Caveman Ninja / Joe & Mac.
    This is a structural skeleton: submodules are stubs. See doc/STATUS.md.
*/

module jtcninja_game(
    `include "jtframe_game_ports.inc" // see $JTFRAME/hdl/inc/jtframe_game_ports.inc
);

// ---------------------------------------------------------------------------
// Main CPU bus
// (main_dout, dsn, main_addr, the audio channels and red/green/blue are
//  generated game ports - declared via mem_ports.inc / common_ports.inc -
//  so they are driven here, not redeclared)
// ---------------------------------------------------------------------------
wire        UDSWn, LDSWn, main_rnw;

// Tilegen (deco16ic x2) chip-select / register interface
wire        pf0_cs, pf1_cs;     // tilegen[0] / tilegen[1] register banks
wire [15:0] pf0_dout, pf1_dout;

// Sprites (decospr)
wire        objram_cs, obj_copy;
wire [ 9:0] oram_addr;
wire [15:0] oram_dout;
// Sprite gfx ROM: the engine drives one logical 32-bit bus (obj_*), fanned out
// to the two parallel 1MB banks obj1 (BA0, planes 0,1) + obj2 (BA1, planes 2,3).
wire [22:2] obj_addr;
wire        obj_cs, obj_ok;
wire [31:0] obj_data;

// DECO 16-bit data strobes (no SDRAM rw bus references this any more, so dsn is
// a plain local wire now that work RAM lives in BRAM).
wire [ 1:0] dsn;

// Palette
wire        pal_cs;

// Protection (DECO 104) -- the critical-path block
// Protection: DECO 104 (cninja) or DECO 146 (edrandy). One parametrized engine,
// instantiated twice and muxed by board. The 146 owns region 6 (0x198xxx,
// A[17]=0); region 8 (0x1a0xxx, A[17]=1) is configuration - the writes are
// ignorable and the reads come back 0, which is what region_selects[0]=6 means.
wire        prot_cs;
wire [15:0] prot_dout, dout104, dout146;
wire [ 7:0] latch104, latch146;
wire        irq104, irq146;
wire        cs104 = edrndy ? 1'b0 : prot_cs;
wire        cs146 = edrndy ? (prot_cs & ~main_addr[17]) : 1'b0;

// Sound. cninja routes the soundlatch through the DECO 104 (prot_*); darkseal
// writes 0x180008 directly (main.v snd_wr/snd_dout). Muxed on the board booleans below.
wire [ 7:0] snd_latch, ds_snd_latch;
wire [ 7:0] prot_snd_latch = edrndy ? latch146 : latch104;
wire        snd_irq;
wire        prot_snd_irq   = edrndy ? irq146 : irq104;
assign      prot_dout      = edrndy ? (main_addr[17] ? 16'd0 : dout146) : dout104;
wire        snd_wr;
wire [ 7:0] snd_dout;
reg  [ 7:0] ds_snd_latch_r;
reg         snd_wr_l;
wire        dseal, cbust, vapor, cninja, edrndy;  // one per board, from the MRA header
// cbuster's soundlatch is a plain generic_latch written from the main bus
// (0x0bc002), exactly like darkseal's 0x180008 - so both use the direct
// snd_wr/snd_dout path (main.v asserts snd_wr per board).
wire        dirsnd = dseal | cbust | vapor;  // vapor: generic latch @0x100007
always @(posedge clk) begin
    snd_wr_l <= snd_wr;
    if( snd_wr ) ds_snd_latch_r <= snd_dout;
end
assign ds_snd_latch = ds_snd_latch_r;
assign snd_latch    = dirsnd ? ds_snd_latch : prot_snd_latch;
assign snd_irq      = dirsnd ? (snd_wr & ~snd_wr_l) : prot_snd_irq;

// Video vertical position (deco_irq raster/vblank lives in main)
wire [ 8:0] vdump;

// Video timing / mix
wire        flip;
wire        cb_pri;    // cbuster TC-4 layer priority (main -> video colmix)
wire [15:0] vprio0, vprio1;  // vaportra m_priority[0..1] (main -> video colmix)

assign dsn        = { UDSWn, LDSWn };
assign objcpu_addr = main_addr[10:1];
assign objcpu_we   = {2{objram_cs & ~main_rnw}} & ~dsn;
assign dip_flip   = flip;
assign debug_view = 8'd0;
// debug_bus[4] picks the tile generator peeked through st_dout. The deco16ic
// register dump has no consumer: JTFRAME_IOCTL_RD is not set, so the core has
// no ioctl_din output and scenes are captured from MAME, not from hardware.
wire [7:0] vid_iodin;

assign objrom_addr = obj_addr;       // engine 32-bit word index -> dw32 port [22:2]
assign objrom_cs   = obj_cs;
assign obj_data    = objrom_data;
assign obj_ok      = objrom_ok;

// ---------------------------------------------------------------------------
// Board select: one boolean per game, latched from the MRA header by the
// generated jtcninja_header (see [header].registers in cfg/mame2mra.toml).
// Scene replay (NOMAIN) primes the SDRAM directly and never runs the download,
// so the header does not arrive - JTFRAME_SIM_GAMEID forces the board there.
// ---------------------------------------------------------------------------
wire hdr_cninja, hdr_cbust, hdr_dseal, hdr_vapor, hdr_edrndy;

jtcninja_header u_header(
    .clk       ( clk        ),
    .header    ( header     ),
    .prog_we   ( prog_we    ),
    .prog_addr ( prog_addr[3:0] ),
    .prog_data ( prog_data  ),
    .cninja    ( hdr_cninja ),
    .cbust     ( hdr_cbust  ),
    .dseal     ( hdr_dseal  ),
    .vapor     ( hdr_vapor  ),
    .edrndy    ( hdr_edrndy )
);

`ifdef JTFRAME_SIM_GAMEID
assign cbust = `JTFRAME_SIM_GAMEID==1;
assign dseal = `JTFRAME_SIM_GAMEID==2;
assign vapor = `JTFRAME_SIM_GAMEID==3;
assign cninja = `JTFRAME_SIM_GAMEID==0;
assign edrndy = `JTFRAME_SIM_GAMEID==4;
`else
assign cbust = hdr_cbust;
assign dseal = hdr_dseal;
assign vapor = hdr_vapor;
assign cninja = hdr_cninja;
assign edrndy = hdr_edrndy;
`endif

/* verilator tracing_off */
jtcninja_main u_main(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .LVBL       ( LVBL      ),
    .LHBL       ( LHBL      ),
    // CPU bus
    .work_we    ( work_we   ),
    .work_dout  ( work_dout ),
    .cpu_addr   ( main_addr ),
    .cpu_dout   ( main_dout ),
    .UDSWn      ( UDSWn     ),
    .LDSWn      ( LDSWn     ),
    .RnW        ( main_rnw  ),
    // Program ROM (work RAM is internal BRAM, no SDRAM bus)
    .rom_cs     ( main_cs   ),
    .rom_data   ( main_data ),
    .rom_ok     ( main_ok   ),
    // Video subsystem chip-selects
    .pf0_cs     ( pf0_cs    ),
    .pf1_cs     ( pf1_cs    ),
    .pf0_dout   ( pf0_dout  ),
    .pf1_dout   ( pf1_dout  ),
    .objram_cs  ( objram_cs ),
    .obj_copy   ( obj_copy  ),
    .obj_dout   ( obj_dout  ),
    .pal_cs     ( pal_cs    ),
    .pal_dout   ( palrw_dout ),
    // Protection (DECO 104) - reads inputs/dips, carries the sound latch
    .prot_cs    ( prot_cs   ),
    .prot_dout  ( prot_dout ),
    // Caveman Ninja Hardware family selector + Dark Seal direct I/O
    .ds         ( dseal     ),
    .cb         ( cbust     ),
    .vp         ( vapor     ),
    .cn         ( cninja    ),
    .er         ( edrndy    ),
    .prot_pri   ( cb_pri    ),
    .vprio0     ( vprio0    ),
    .vprio1     ( vprio1    ),
    .snd_wr     ( snd_wr    ),
    .snd_dout   ( snd_dout  ),
    .joystick1  ( joystick1 ),
    .joystick2  ( joystick2 ),
    .cab_1p     ( cab_1p    ),
    .coin       ( coin      ),
    .dipsw      ( dipsw[15:0] ),
    // misc
    .vdump      ( vdump     ),
    .dip_pause  ( dip_pause )
);

/* verilator tracing_off */
jtcninja_deco104 u_prot(          // DECO 104 - cninja / joemac
    .rst        ( rst       ),
    .clk        ( clk       ),
    .LVBL       ( LVBL      ),
    .cs         ( cs104     ),
    .addr       ( main_addr[13:1] ),   // offset within the 0x4000 prot region
    .din        ( main_dout ),
    .dout       ( dout104   ),
    .rnw        ( main_rnw  ),
    .dsn        ( dsn       ),
    // Cabinet inputs (muxed/scrambled by the chip)
    .joystick1  ( joystick1 ),
    .joystick2  ( joystick2 ),
    .cab_1p     ( cab_1p    ),
    .coin       ( coin      ),
    .service    ( service   ),
    .dip_test   ( dip_test  ),
    .dipsw      ( dipsw[15:0] ),
    // Sound (cninja path; muxed against the darkseal direct latch above)
    .snd_latch  ( latch104  ),
    .snd_irq    ( irq104    )
);

jtcninja_deco104 #(                // DECO 146 - edrandy. No magic read-address
    .TABLE    ("jtcninja_deco146_table.hex"),   // xor (deco146.cpp disables it)
    .USE_MAGIC(0),
    .XOR_PORT (8'h2c), .NAND_PORT(8'h36),
    .SND_PORT (8'h64), .BANK_PORT(8'h78)
) u_prot146(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .LVBL       ( LVBL      ),
    .cs         ( cs146     ),
    .addr       ( main_addr[13:1] ),
    .din        ( main_dout ),
    .dout       ( dout146   ),
    .rnw        ( main_rnw  ),
    .dsn        ( dsn       ),
    .joystick1  ( joystick1 ),
    .joystick2  ( joystick2 ),
    .cab_1p     ( cab_1p    ),
    .coin       ( coin      ),
    .service    ( service   ),
    .dip_test   ( dip_test  ),
    .dipsw      ( dipsw[15:0] ),
    .snd_latch  ( latch146  ),
    .snd_irq    ( irq146    )
);

/* verilator tracing_on */
jtcninja_snd u_snd(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen_snd    ( cen_snd   ),
    .cen_opn    ( cen_opn   ),
    .cen_opm    ( cen_opm   ),
    .cen_oki1   ( cen_oki1  ),
    .cen_oki2   ( cen_oki2  ),
    .dseal      ( dseal     ),
    // From main CPU (via DECO 104 latch)
    .latch      ( snd_latch ),
    .snd_irq    ( snd_irq   ),
    // Program ROM: 64kB HuC6280 program in BA0, above the sprite slot
    .sndram_addr( sndram_addr ),
    .sndram_din ( sndram_din  ),
    .sndram_we  ( sndram_we   ),
    .sndram_dout( sndram_dout ),
    .rom_addr   ( snd_addr  ),
    .rom_cs     ( snd_cs    ),
    .rom_data   ( snd_data  ),
    .rom_ok     ( snd_ok    ),
    // OKI #1
    .oki1_addr  ( oki1_addr ),
    .oki1_cs    ( oki1_cs   ),
    .oki1_data  ( oki1_data ),
    .oki1_ok    ( oki1_ok   ),
    // OKI #2
    .oki2_addr  ( oki2_addr ),
    .oki2_cs    ( oki2_cs   ),
    .oki2_data  ( oki2_data ),
    .oki2_ok    ( oki2_ok   ),
    // Mixed channels (YM2151 is stereo: opm_l/opm_r)
    .opn        ( opn       ),
    .psg        ( psg       ),
    .opm_l      ( opm_l     ),
    .opm_r      ( opm_r     ),
    .pcm1       ( pcm1      ),
    .pcm2       ( pcm2      )
);

jtdeco_sprram u_sprram(
    .rst        ( rst         ),
    .clk        ( clk         ),
    .cen        ( pxl_cen     ),
    .buffered   ( 1'b1        ),
    .start      ( obj_copy    ),
    .busy       (             ),
    .ram_addr   ( objram_addr ),
    .ram_data   ( objram_dout ),
    .video_addr ( oram_addr   ),
    .video_data ( oram_dout   )
);

/* verilator tracing_off */
jtcninja_video u_video(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl2_cen   ( pxl2_cen  ),
    .pxl_cen    ( pxl_cen   ),
    .gfx_en     ( gfx_en    ),
    .flip       ( flip      ),
    .dseal      ( dseal     ),
    .cbust      ( cbust     ),
    .vapor      ( vapor     ),
    .cbpri      ( cb_pri    ),
    .vprio0     ( vprio0    ),
    .vprio1     ( vprio1    ),
    // CPU interface (widened to [19:1] so video can decode darkseal's exploded
    // tilegen/palette regions; cninja only needs [15:1])
    .cpu_addr   ( main_addr[19:1] ),
    .cpu_dout   ( main_dout ),
    .cpu_dsn    ( dsn       ),
    .cpu_rnw    ( main_rnw  ),
    .pf0_cs     ( pf0_cs    ),
    .pf1_cs     ( pf1_cs    ),
    .pf0_dout   ( pf0_dout  ),
    .pf1_dout   ( pf1_dout  ),
    .oram_addr  ( oram_addr ),
    .oram_dout  ( oram_dout ),
    .pal_cs     ( pal_cs     ),
    .palrw_addr ( palrw_addr ),
    .palrw_we   ( palrw_we   ),
    .pal_addr   ( pal_addr   ),
    .pal_dout   ( pal_dout   ),
    // Tile ROMs (BA2)
    .char_cs    ( char_cs   ),
    .char_addr  ( char_addr ),
    .char_data  ( char_data ),
    .char_ok    ( char_ok   ),
    .scr1_cs    ( scr1_cs   ),
    .scr1_addr  ( scr1_addr ),
    .scr1_data  ( scr1_data ),
    .scr1_ok    ( scr1_ok   ),
    .scr2_cs    ( scr2_cs   ),
    .scr2_addr  ( scr2_addr ),
    .scr2_data  ( scr2_data ),
    .scr2_ok    ( scr2_ok   ),
    .scr3_cs    ( scr3_cs   ),
    .scr3_addr  ( scr3_addr ),
    .scr3_data  ( scr3_data ),
    .scr3_ok    ( scr3_ok   ),
    // Sprite ROM (BA3)
    .obj_cs     ( obj_cs    ),
    .obj_addr   ( obj_addr  ),
    .obj_data   ( obj_data  ),
    .obj_ok     ( obj_ok    ),
    .ioctl_addr ( ioctl_addr[4:0] ),
    .ioctl_din  ( vid_iodin ),
    .debug_bus  ( debug_bus ),
    .st_dout    ( st_dout   ),
    // Vertical position
    .vdump      ( vdump     ),
    // Video output
    .HS         ( HS        ),
    .VS         ( VS        ),
    .LHBL       ( LHBL      ),
    .LVBL       ( LVBL      ),
    .red        ( red       ),
    .green      ( green     ),
    .blue       ( blue      )
);

wire _unused = &{1'b0, vid_iodin, ioctl_addr[25:5]};

endmodule
