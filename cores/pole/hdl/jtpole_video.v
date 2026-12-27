/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Video board (sheets 10B-15B): sync chain, tiles, road, sprites and colour mixer.
// See doc/video.md

module jtpole_video(
    input             rst,
    input             clk,
    input             pxl_cen,      // 6.144 MHz
    output     [ 8:0] hdump,
    output     [ 8:0] vdump,
    output            LHBL,
    output            LVBL,
    output            HS,
    output            VS,
    // registers
    input      [ 9:0] vhp,          // background horizontal position
    input      [11:0] rvp,          // road vertical position
    input             chacl,        // alpha colour enable
    input             gear_show,    // HIGH/LOW gear indicator, not on the PCB
    input             gear_hi,      // 1 for high gear
    // video RAMs, video port
    output     [11:1] ov_addr,      // object RAM
    input      [15:0] ov_data,
    output     [11:1] rav_addr,     // road + alpha RAM
    input      [15:0] rav_data,
    output     [11:1] vv_addr,      // view RAM
    input      [15:0] vv_data,
    // alpha ROM 7N
    output     [12:1] alpha_addr,
    output            alpha_cs,
    input             alpha_ok,
    input      [15:0] alpha_data,
    // view ROM 6N
    output     [12:1] view_addr,
    output            view_cs,
    input             view_ok,
    input      [15:0] view_data,
    // road ROMs 2L, 2M, 2N
    output     [12:0] road0_addr,
    output            road0_cs,
    input             road0_ok,
    input      [ 7:0] road0_data,
    output     [12:0] road1_addr,
    output            road1_cs,
    input             road1_ok,
    input      [ 7:0] road1_data,
    output     [11:0] road2_addr,
    output            road2_cs,
    input             road2_ok,
    input      [ 7:0] road2_data,
    // sprite ROMs and scaling ROM 11N
    output     [13:1] obj_addr,
    input      [15:0] obj_data,
    output     [15:1] objbig_addr,
    input      [15:0] objbig_data,
    output     [11:0] zoom_addr,
    input      [ 7:0] zoom_data,
    // PROMs
    output     [ 7:0] pal_addr,     // 11E, 11D, 11C
    input      [ 3:0] rpal_data,
    input      [ 3:0] gpal_data,
    input      [ 3:0] bpal_data,
    output     [ 7:0] apal_addr,    // 8M alpha colour
    input      [ 3:0] apal_data,
    output     [ 7:0] vpal_addr,    // 5K background colour
    input      [ 3:0] vpal_data,
    output     [ 7:0] vpos_addr,    // 2D, 2C, 2B vertical position
    input      [ 3:0] vpos0_data,
    input      [ 3:0] vpos1_data,
    input      [ 3:0] vpos2_data,
    output     [ 9:0] rdpal_addr,   // 4L road colour
    input      [ 3:0] rdpal_data,
    output     [ 9:0] opal_addr,    // 12H sprite colour
    input      [ 3:0] opal_data,
    // colour output
    output     [ 7:0] red,
    output     [ 7:0] green,
    output     [ 7:0] blue,
    // debug
    input      [ 3:0] gfx_en,
    input      [ 7:0] debug_bus,
    output     [ 7:0] st_dout
);

localparam [8:0] HDLY  = 9'd16,
                 // vdump moves to the next line here. The road RAM reads,
                 // the sprite scan and the tile H jump depend on it
                 HNEXT = 9'd300;
// the tile layers present map column x at H = x+HDLY-TDLY
localparam [8:0] TDLY = 9'd11;

wire [10:0] road_raddr;
wire [15:0] alpha_word;
wire [ 9:0] alpha_vram, view_vram;
wire [ 8:0] hpos, view_h, hcol, vrender;
wire [ 7:0] alpha_pxl, view_pxl, overruns, road_misses;
wire [ 3:0] obj_pxl;
wire        road_rcs;
reg  [ 7:0] gear_chr;
reg         blank, gear_cell;
`ifdef SIMULATION
integer     alpha_late=0, view_late=0;
wire        tile_vis;
`endif

// the H count goes 0-383 but the maps are 256 or 512 wide: move the jump
// of the count to the blanking (HNEXT), before the fetches of the line start
assign hpos       = (hdump>=HNEXT ? hdump+9'd128 : hdump) - (HDLY-TDLY);
assign view_h     = hpos + vhp[8:0];
assign hcol       = hdump - (HDLY-9'd2);
assign rav_addr   = road_rcs ? road_raddr : { 1'b1, alpha_vram };
assign vv_addr    = { 1'b0, view_vram  };
// the race screens fill the alpha map with 0124 (blank, colour 1)
assign alpha_word = gear_cell && rav_data==16'h0124 ? { 8'h01, gear_chr } : rav_data;
// debug_bus[7:5]=3 in jtpole_game. 0x60: visible lines whose sprites did
// not finish in time. 0x61: road rows not loaded before their line
assign st_dout    = debug_bus[0] ? road_misses : overruns;
`ifdef SIMULATION
assign tile_vis   = LVBL && hdump>=HDLY-9'd8 && hdump<HDLY+9'd256;
`endif

// Gear indicator: HIGH or LOW at row 28, columns 27-30, in the game font.
// Registered as the RAM output, so it matches the address read
always @(posedge clk) begin
    gear_cell <= gear_show && rav_addr[11:6]=={1'b1,5'd28} && rav_addr[5:1]>=5'd27 && rav_addr[5:1]<=5'd30;
    case( {gear_hi, rav_addr[2:1]} )
        3'b0_11: gear_chr <= 8'h24; // blank
        3'b0_00: gear_chr <= 8'h15; // L
        3'b0_01: gear_chr <= 8'h18; // O
        3'b0_10: gear_chr <= 8'h20; // W
        3'b1_11: gear_chr <= 8'h11; // H
        3'b1_00: gear_chr <= 8'h12; // I
        3'b1_01: gear_chr <= 8'h10; // G
        3'b1_10: gear_chr <= 8'h11; // H
    endcase
end

// COMPBLANK at the colour mixer input, two pixels ahead of LHBL
always @(posedge clk) if(pxl_cen) begin
    if( hdump==HDLY-9'd3   ) blank <= ~LVBL;
    if( hdump==HDLY+9'd253 ) blank <= 1;
end

`ifdef SIMULATION
// tile ROM data that arrives late becomes zeros in jtframe_tilemap. Bank 2
// also serves the road rows: count the late tile loads of the visible area
always @(posedge clk) if( !rst && pxl_cen && tile_vis ) begin
    if( u_alpha.u_tilemap.zero && !alpha_ok ) begin
        alpha_late <= alpha_late+1;
        if( alpha_late<10 || alpha_late%1000==999 )
            $display("jtpole_video: alpha ROM data late at V=%0d H=%0d (%0d in total)", vdump, hdump, alpha_late+1);
    end
    if( u_view.u_tilemap.zero && !view_ok ) begin
        view_late <= view_late+1;
        if( view_late<10 || view_late%1000==999 )
            $display("jtpole_video: view ROM data late at V=%0d H=%0d (%0d in total)", vdump, hdump, view_late+1);
    end
end
`endif

jtframe_vtimer #(
    .VB_START   ( 9'd239    ),
    .VB_END     ( 9'd015    ),
    .VCNT_END   ( 9'd263    ),
    .VS_START   ( 9'd258    ),
    .HB_END     ( HDLY-9'd1 ),
    .HB_START   ( HDLY+9'd255),
    .HCNT_END   ( 9'd383    ),
    .HS_START   ( 9'd320    ),
    .HS_END     ( 9'd352    ),
    .H_VNEXT    ( HNEXT     )
) u_vtimer(
    .clk        ( clk       ),
    .pxl_cen    ( pxl_cen   ),
    .vdump      ( vdump     ),
    .vrender    ( vrender   ),
    .vrender1   (           ),
    .H          ( hdump     ),
    .Hinit      (           ),
    .Vinit      (           ),
    .LHBL       ( LHBL      ),
    .LVBL       ( LVBL      ),
    .HS         ( HS        ),
    .VS         ( VS        )
);

jtpole_tiles u_alpha(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .pxl_cen    ( pxl_cen       ),

    .hpos       ( hpos[7:0]     ),
    .vpos       ( vdump[7:0]    ),
    .code8_en   ( 1'b1          ),
    .pal_en     ( chacl         ),

    .vram_addr  ( alpha_vram    ),
    .vram_data  ( alpha_word    ),

    .rom_addr   ( alpha_addr    ),
    .rom_cs     ( alpha_cs      ),
    .rom_ok     ( alpha_ok      ),
    .rom_data   ( alpha_data    ),

    .pxl        ( alpha_pxl     )
);

jtpole_tiles #(
    .MAP_HW     ( 9             ),
    .MAP_VW     ( 7             ),
    .COLSCAN    ( 1             )
) u_view(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .pxl_cen    ( pxl_cen       ),

    .hpos       ( view_h        ),
    .vpos       ( vdump[6:0]    ),
    .code8_en   ( chacl         ),
    .pal_en     ( 1'b1          ),

    .vram_addr  ( view_vram     ),
    .vram_data  ( vv_data       ),

    .rom_addr   ( view_addr     ),
    .rom_cs     ( view_cs       ),
    .rom_ok     ( view_ok       ),
    .rom_data   ( view_data     ),

    .pxl        ( view_pxl      )
);

jtpole_road #(.HNEXT(HNEXT)) u_road(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .pxl_cen    ( pxl_cen       ),

    .hdump      ( hdump         ),
    .hpos       ( hcol          ),
    .vdump      ( vdump[7:0]    ),
    .rvp        ( rvp           ),

    .ram_cs     ( road_rcs      ),
    .ram_addr   ( road_raddr    ),
    .ram_data   ( rav_data      ),

    .vpos_addr  ( vpos_addr     ),
    .vpos0_data ( vpos0_data    ),
    .vpos1_data ( vpos1_data    ),
    .vpos2_data ( vpos2_data    ),

    .road0_addr ( road0_addr    ),
    .road0_cs   ( road0_cs      ),
    .road0_ok   ( road0_ok      ),
    .road0_data ( road0_data    ),
    .road1_addr ( road1_addr    ),
    .road1_cs   ( road1_cs      ),
    .road1_ok   ( road1_ok      ),
    .road1_data ( road1_data    ),
    .road2_addr ( road2_addr    ),
    .road2_cs   ( road2_cs      ),
    .road2_ok   ( road2_ok      ),
    .road2_data ( road2_data    ),

    .pxl        ( rdpal_addr    ),
    .misses     ( road_misses   )
);

jtpole_obj u_obj(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .pxl_cen    ( pxl_cen       ),

    .LHBL       ( LHBL          ),
    .hcol       ( hcol          ),
    .vrender    ( vrender[7:0]  ),

    .ram_addr   ( ov_addr       ),
    .ram_data   ( ov_data       ),

    .zoom_addr  ( zoom_addr     ),
    .zoom_data  ( zoom_data     ),

    .obj_addr   ( obj_addr      ),
    .obj_data   ( obj_data      ),
    .objbig_addr( objbig_addr   ),
    .objbig_data( objbig_data   ),

    .opal_addr  ( opal_addr     ),
    .opal_data  ( opal_data     ),

    .pxl        ( obj_pxl       ),
    .overruns   ( overruns      )
);

jtpole_colmix u_colmix(
    .clk        ( clk           ),
    .pxl_cen    ( pxl_cen       ),
    .v128       ( vdump[7]      ),
    .blank      ( blank         ),

    .alpha      ( alpha_pxl     ),
    .view       ( view_pxl      ),
    .road       ( rdpal_data    ),
    .obj        ( obj_pxl       ),

    .apal_addr  ( apal_addr     ),
    .apal_data  ( apal_data     ),
    .vpal_addr  ( vpal_addr     ),
    .vpal_data  ( vpal_data     ),
    .pal_addr   ( pal_addr      ),
    .rpal_data  ( rpal_data     ),
    .gpal_data  ( gpal_data     ),
    .bpal_data  ( bpal_data     ),

    .red        ( red           ),
    .green      ( green         ),
    .blue       ( blue          ),
    .gfx_en     ( gfx_en        )
);

endmodule
