/*  This file is part of JTCORES. GPLv3. See jtosman_game.v header.
    Author: Andrea Bogazzi.

    The DE156 ARM addresses these 16-bit devices at 32-bit (4-byte) spacing, so the
    CPU index is cpu_addr[N:2].
*/
module jtosman_video(
    input             rst,
    input             clk,
    input             pxl2_cen,
    input             pxl_cen,
    input    [ 3:0]   gfx_en,
    input             flip,
    input             pal888,   // header: xBGR888 32-bit palette (hvysmsh)
    input             wc,

    // CPU interface
    input    [16:1]   cpu_addr,
    input    [15:0]   cpu_dout,
    input             cpu_rnw,
    input    [ 1:0]   dsn,
    input             pf_cs,
    input             pfram_cs,
    input             rowscr_cs,
    output   [15:0]   pf_dout,
    // board BRAMs live in mem.yaml; the engines only drive the read buses
    output   [ 9:0]   pal_rd,
    input    [15:0]   pal_dout,     // low half (xBGR555 / RG of xBGR888)
    input    [15:0]   palh_dout,    // high half (B of xBGR888)
    output   [10:0]   obj_oaddr,
    input    [15:0]   oram_dout,
    output            gfx1_cs,
    output   [20:2]   gfx1_addr,
    input    [31:0]   gfx1_data,
    input             gfx1_ok,
    output            gfx2_cs,
    output   [20:2]   gfx2_addr,
    input    [31:0]   gfx2_data,
    input             gfx2_ok,

    // sprite gfx ROM (BA3)
    output            obj_cs,
    output   [22:2]   obj_addr,
    input    [31:0]   obj_data,
    input             obj_ok,

    output   [ 8:0]   vdump,
    output            HS,
    output            VS,
    output            LHBL,
    output            LVBL,
    output   [ 7:0]   red,
    output   [ 7:0]   green,
    output   [ 7:0]   blue
);

wire        wr    = ~cpu_rnw;
wire [ 1:0] wmask = ~dsn;
wire [ 8:0] hdump, vrender;
localparam [8:0] HLAST = 9'd441;


// ---- timing: 320x240 from nslasher's set_raw(28MHz/4, 442, 0, 320, 274, 8, 248)
//      (fghthist.cpp; same DECO video chips): 7 MHz dot clock, htotal 442, vtotal 274
//      -> H=15.84 kHz, 57.79 Hz. HS placed as in cninja (same 274-line house grid). ----
jtframe_vtimer #(
    .VB_START ( 9'd247 ), .VB_END( 9'd7 ), .VCNT_END( 9'd273 ), .VS_START( 9'd254 ),
    .HB_START ( 9'd319 ), .HB_END( HLAST ), .HS_START( 9'd364 ), .HINIT( 9'd319 )
) u_vtimer(
    .clk( clk ), .pxl_cen( pxl_cen ),
    .vdump( vdump ), .vrender( vrender ), .vrender1(),
    .H( hdump ), .Hinit(), .Vinit(),
    .LHBL( LHBL ), .LVBL( LVBL ), .HS( HS ), .VS( VS )
);

`ifdef SIMSCENE
localparam PF1_F="pf1.bin", PF2_F="pf2.bin", RS_F="rs.bin";
`else
localparam PF1_F="", PF2_F="", RS_F="";
`endif

wire        pf1_sel = pfram_cs & ~cpu_addr[14];
wire        pf2_sel = pfram_cs &  cpu_addr[14];
wire [15:0] pf1_q, pf2_q, ctrl_q, rs_q, bank_ctl;
wire [ 7:0] pf1_pxl, pf2_pxl;
wire        pf1_romcs, pf2_romcs, pf1_romok, pf2_romok;
wire [20:2] pf1_roma, pf2_roma;
wire [31:0] pf1_romdata, pf2_romdata;

assign pf_dout = pf_cs ? ctrl_q : rowscr_cs ? rs_q : cpu_addr[14] ? pf2_q : pf1_q;

jtcninja_deco16ic #(
    .SIMFILE1 ( PF1_F       ),
    .SIMFILE2 ( PF2_F       ),
    .SIMFILRS ( RS_F        ),
    .COLS     ( 42          ),
    .HLAST    ( HLAST-9'd1  ),
    .PFAW     ( 11          ),
    .RSAW     ( 11          ),
    .BANKW    ( 2           ),
    .ENDIAN   ( 0           )
) u_tilegen(
    .rst            ( rst                           ),
    .clk            ( clk                           ),
    .pxl_cen        ( pxl_cen                       ),
    .render_en      ( 2'b11                          ),
    .hs             ( HS                            ),
    .vdump          ( vdump                         ),
    .hdump          ( hdump                         ),
    .flip           ( flip                          ),
    .fullheight     ( 1'b0                          ),
    .scrollx_offset ( 16'd0                         ),
    .cpu_addr       ( cpu_addr[12:2]                ),
    .cpu_dout       ( cpu_dout                      ),
    .pf1_we         ( {2{pf1_sel & wr}} & wmask     ),
    .pf2_we         ( {2{pf2_sel & wr}} & wmask     ),
    .ctrl_addr      ( cpu_addr[4:2]                 ),
    .ctrl_cs        ( pf_cs                         ),
    .cpu_rnw        ( cpu_rnw                       ),
    .cpu_dsn        ( dsn                           ),
    .ctrl_dout      ( ctrl_q                        ),
    .flip_ctl       (                               ),
    .pf2_enabled    (                               ),
    .pf1_dout       ( pf1_q                         ),
    .pf2_dout       ( pf2_q                         ),
    .bank_ctl       ( bank_ctl                      ),
    .pf1_pswap      ( 1'b0                          ),
    .pf2_pswap      ( 1'b0                          ),
    .pf1_rowmajor   ( 1'b0                          ),
    .pf2_rowmajor   ( 1'b0                          ),
    .pf1_bank       ( bank_ctl[6:4]                 ),
    .pf2_bank       ( bank_ctl[14:12]               ),
    .rs_split       ( 1'b1                          ),
    .rs_addr        ( {cpu_addr[14],cpu_addr[12:2]} ),
    .rs_we          ( {2{rowscr_cs & wr}} & wmask   ),
    .rs_dout        ( rs_q                          ),
    .pf1_pxl        ( pf1_pxl                       ),
    .pf2_pxl        ( pf2_pxl                       ),
    .pf1_romcs      ( pf1_romcs                     ),
    .pf1_roma       ( pf1_roma                      ),
    .pf1_romdata    ( pf1_romdata                   ),
    .pf1_romok      ( pf1_romok                     ),
    .pf2_romcs      ( pf2_romcs                     ),
    .pf2_roma       ( pf2_roma                      ),
    .pf2_romdata    ( pf2_romdata                   ),
    .pf2_romok      ( pf2_romok                     ),
    .ioctl_addr     ( 4'd0                          ),
    .ioctl_din      (                               ),
    .debug_bus      ( 8'd0                          ),
    .st_dout        (                               )
);

// ---- sprite RAM : 0x190000. port1 read by the sprite engine ----
wire [15:0] obj_odout = oram_dout;

// ---- sprites: DECO chip-52 (jtcninja_decospr, MXC-06). CODEW=16 for osman's 8MB gfx.
//      simpl156 set_flip_screen(true): sprite flip is inverted vs the tilemaps.
wire [11:0] obj_pxl;
wire [22:2] sprite_addr;
assign obj_addr = wc ? {2'd0,sprite_addr[20:2]} : sprite_addr;
// The two-pixel prefetch wraps at the 442-pixel scanline boundary.
wire [ 8:0] hdump_obj = hdump >= HLAST-9'd1 ? hdump-(HLAST-9'd1) : hdump+9'd2;
jtcninja_decospr #(
    .CODEW    ( 16     ),
    .SPRW     ( 9      ),
    .LASTSPR  ( 319    ),
    .XVIS_END ( 9'd321 )
) u_obj(
    .rst           ( rst         ),
    .clk           ( clk         ),
    .pxl_cen       ( pxl_cen     ),
    .flip          ( ~flip       ),
    .pswap         ( 1'b1        ),
    .HS            ( HS          ),
    .LHBL          ( LHBL        ),
    .LVBL          ( LVBL        ),
    .vrender       ( vrender     ),
    .hdump         ( hdump_obj   ),
    .flash_visible ( 1'b0        ),
    .oram_addr     ( obj_oaddr   ),
    .oram_dout     ( obj_odout   ),
    .rom_cs        ( obj_cs      ),
    .rom_addr      ( sprite_addr ),
    .rom_data      ( obj_data    ),
    .rom_ok        ( obj_ok      ),
    .pxl           ( obj_pxl     )
);

wire [10:0] pf1_key, pf2_key, pf1_phys, pf2_phys;
wire [31:0] pf1_plain, pf2_plain;

jtdeco56 #(
    .WORDS ( 2 )
) u_deco56(
    .clk       ( clk       ),
    .logical1  ( pf1_key   ),
    .logical2  ( pf2_key   ),
    .din1      ( gfx1_data ),
    .din2      ( gfx2_data ),
    .physical1 ( pf1_phys  ),
    .physical2 ( pf2_phys  ),
    .dout1     ( pf1_plain ),
    .dout2     ( pf2_plain )
);

jtdeco56_rom #(
    .AW ( 19 )
) u_pf1_dec(
    .rst            ( rst         ),
    .clk            ( clk         ),
    .encrypted      ( 1'b1        ),
    .cs             ( pf1_romcs   ),
    .addr           ( pf1_roma    ),
    .sdr_cs         ( gfx1_cs     ),
    .sdr_addr       ( gfx1_addr   ),
    .sdr_data       ( gfx1_data   ),
    .key_addr       ( pf1_key     ),
    .physical_addr  ( pf1_phys    ),
    .decrypted_data ( pf1_plain   ),
    .data           ( pf1_romdata ),
    .ok             ( pf1_romok   ),
    .sdr_ok         ( gfx1_ok     )
);

jtdeco56_rom #(
    .AW ( 19 )
) u_pf2_dec(
    .rst            ( rst         ),
    .clk            ( clk         ),
    .encrypted      ( 1'b1        ),
    .cs             ( pf2_romcs   ),
    .addr           ( pf2_roma    ),
    .sdr_cs         ( gfx2_cs     ),
    .sdr_addr       ( gfx2_addr   ),
    .sdr_data       ( gfx2_data   ),
    .key_addr       ( pf2_key     ),
    .physical_addr  ( pf2_phys    ),
    .decrypted_data ( pf2_plain   ),
    .data           ( pf2_romdata ),
    .ok             ( pf2_romok   ),
    .sdr_ok         ( gfx2_ok     )
);

// ---- colour mixer ----
jtosman_colmix u_colmix(
    .clk        ( clk        ),
    .pxl_cen    ( pxl_cen    ),
    .LHBL       ( LHBL       ),
    .LVBL       ( LVBL       ),
    .pf1_pxl    ( pf1_pxl    ),
    .pf2_pxl    ( pf2_pxl    ),
    .obj_pxl    ( obj_pxl    ),
    .pal_addr   ( pal_rd     ),
    .pal_data   ( pal_dout   ),
    .palhi_data ( palh_dout  ),
    .pal888     ( pal888     ),
    .wc         ( wc         ),
    .red        ( red        ),
    .green      ( green      ),
    .blue       ( blue       )
);

endmodule
