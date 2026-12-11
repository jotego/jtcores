/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-12-2026 */

// Video timing, from the PALs IC10 (315-5137/5152) and IC11 (315-5138)
// 20 MHz crystal: 5 MHz pixel clock for the H counter, 320x260 total
//   H: 000-0FF visible, 1C0-1FF blank (H8). HSYNC 1CB-1E2
//   V: 00-DF visible, E0-FF and 00-03 blank (260 lines). VSYNC EC-EF
// Sprites and horizontal scroll have half-pixel resolution, so the video
// output runs at 10 MHz with 512 pixels per line
module jtsys1_video(
    input             rst,
    input             clk,

    output            pxl2_cen,
    output            pxl_cen,
    output            LHBL,
    output            LVBL,
    output            HS,
    output            VS,
    output            vram_rel,  // VRAM access slot for the CPU
    output            vint,      // main CPU interrupt (IC11 pin 15)
    output      [8:0] vdump,
    output            hinit,

    input             flip,
    input             rowscr,
    input             sys1,
    input             palram,
    input             blank,
    input             plychg,
    input             pal_cpu,
    input             pal_we,
    input       [7:0] cpu_dout,
    input             obj_cpu,   // CPU access to the sprite RAM

    // CPU access to collision registers
    input      [11:0] col_addr,
    input             col_cs,
    input             col_we,
    output reg  [7:0] col_dout,

    // RAM
    output     [13:1] vrd_addr,
    input      [15:0] vrd_data,
    output     [10:0] ord_addr,
    input       [7:0] ord_data,
    output      [7:0] ord_din,
    output            ord_we,
    output     [10:0] prd_addr,
    input       [7:0] prd_data,
    output      [7:0] cpal_addr,
    input       [3:0] rpal_data,
    input       [3:0] gpal_data,
    input       [3:0] bpal_data,
    output      [7:0] lut_addr,
    input       [3:0] lut_data,

    // ROM
    output     [16:2] fg_addr,
    output            fg_cs,
    input      [31:0] fg_data,
    input             fg_ok,

    output     [16:2] bg_addr,
    output            bg_cs,
    input      [31:0] bg_data,
    input             bg_ok,

    output     [17:2] obj_addr,
    output            obj_cs,
    input      [31:0] obj_data,
    input             obj_ok,

    output      [3:0] red,
    output      [3:0] green,
    output      [3:0] blue,
    input       [3:0] gfx_en,
    input       [7:0] debug_bus
);

wire [ 8:0] H, vrender, vrender1;
wire [10:0] fg_pxl, bg_pxl;
wire [ 8:0] obj_pxl;
wire        lhbl_t, lvbl_t, mix_col, mix_sum, spr_col, spr_sum, vinit, cen5;
reg  [ 1:0] cnt;
reg         hsub, col_we_l;
wire [ 8:0] hdump;
reg  [ 8:0] vr_last;
reg  [ 2:0] lhbl_sh, lvbl_sh;
reg         hvis_d, lvbl_d;
reg         start;

// 40 MHz clock: 20 MHz pxl2_cen, 10 MHz pxl_cen, 5 MHz H counter
assign pxl2_cen = cnt[0];
assign pxl_cen  = cnt==3;
assign cen5     = pxl_cen & hsub;
// IC42 LS164 taps QB/QF (H[2:0]=1 and 5) release the halted CPU clock
assign vram_rel = pxl_cen && !hsub && H[1:0]==1;
assign vint     = vdump==9'h0DF; // whole line, not cleared by the CPU
// blanking delayed like the RGB pipeline
assign LHBL     = lhbl_sh[2];
assign LVBL     = lvbl_sh[2];
assign hdump    = { H[7:0], hsub };

always @(posedge clk) begin
    cnt <= cnt + 2'd1;
    if( pxl_cen ) begin
        hsub    <= ~hsub;
        lhbl_sh <= { lhbl_sh[1:0], hvis_d };
        lvbl_sh <= { lvbl_sh[1:0], lvbl_d };
        lvbl_d  <= lvbl_t;
        hvis_d  <= ~H[8]; // aligned with the layer pixels
    end
end

// line start for the renderers
always @(posedge clk) begin
    vr_last <= vrender;
    start   <= vr_last != vrender;
end

// H8 (LHBL) clocks the V counter, so V changes at the start of the blanking
// vdump[7:0] is the PCB V counter, vdump[8] marks the second 00-03 pass
jtframe_vtimer #(
    .HCNT_START ( 9'h1C0 ),
    .HCNT_END   ( 9'h0FF ),
    .HB_START   ( 9'h0FF ),
    .HB_END     ( 9'h1FF ),
    .HS_START   ( 9'h1CA ),
    .HS_END     ( 9'h1E2 ),
    .H_VNEXT    ( 9'h0FF ),
    .H_VB       ( 9'h0FF ),
    .HINIT      ( 9'h0FF ),
    .V_START    ( 9'h000 ),
    .VB_START   ( 9'h0DF ),
    .VB_END     ( 9'h103 ),
    .VS_START   ( 9'h0EC ),
    .VS_END     ( 9'h0F0 ),
    .VCNT_END   ( 9'h103 )
) u_vtimer(
    .clk        ( clk       ),
    .pxl_cen    ( cen5      ),
    .vdump      ( vdump     ),
    .vrender    ( vrender   ),
    .vrender1   ( vrender1  ),
    .H          ( H         ),
    .Hinit      ( hinit     ),
    .Vinit      ( vinit     ),
    .LHBL       ( lhbl_t    ),
    .LVBL       ( lvbl_t    ),
    .HS         ( HS        ),
    .VS         ( VS        )
);

// Collision registers
// F000-F3FF mixer collision, F400 clears its summary
// F800-FBFF sprite collision, FC00 clears its summary
// Reads return the collision bit in D0 and the summary in D7
wire col_wr = col_cs & col_we & ~col_we_l;

always @(posedge clk) begin
    col_we_l <= col_cs & col_we;
    col_dout <= col_addr[11] ? { spr_sum, 6'h3f, spr_col } :
                               { mix_sum, 6'h3f, mix_col };
end

jtsys1_tiles u_tiles(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( pxl_cen   ),
    .cen        ( cen5      ),
    .start      ( start     ),
    .hs         ( HS        ),
    .flip       ( flip      ),
    .rowscr     ( rowscr    ),
    .sys1       ( sys1      ),
    .vdump      ( vdump     ),
    .vrender    ( vrender   ),
    .hdump      ( H         ),
    .vrd_addr   ( vrd_addr  ),
    .vrd_data   ( vrd_data  ),
    .fg_addr    ( fg_addr   ),
    .fg_cs      ( fg_cs     ),
    .fg_data    ( fg_data   ),
    .fg_ok      ( fg_ok     ),
    .bg_addr    ( bg_addr   ),
    .bg_cs      ( bg_cs     ),
    .bg_data    ( bg_data   ),
    .bg_ok      ( bg_ok     ),
    .fg_pxl     ( fg_pxl    ),
    .bg_pxl     ( bg_pxl    ),
    .debug_bus  ( debug_bus )
);

jtsys1_obj u_obj(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen5       ( cen5      ),
    .flip       ( flip      ),
    .sys1       ( sys1      ),
    .vdump      ( vdump     ),
    .hdump      ( hdump     ),
    .hvis       ( ~H[8]     ),
    .pxl_cen    ( pxl_cen   ),
    .cpu_acc    ( obj_cpu   ),
    .ord_addr   ( ord_addr  ),
    .ord_data   ( ord_data  ),
    .ord_din    ( ord_din   ),
    .ord_we     ( ord_we    ),
    .rom_addr   ( obj_addr  ),
    .rom_cs     ( obj_cs    ),
    .rom_data   ( obj_data  ),
    .rom_ok     ( obj_ok    ),
    .col_addr   ( col_addr[9:0] ),
    .col_clr    ( col_wr && col_addr[11:10]==2 ),
    .col_sumclr ( col_wr && col_addr[11:10]==3 ),
    .col_dout   ( spr_col   ),
    .col_sum    ( spr_sum   ),
    .pxl        ( obj_pxl   )
);

jtsys1_colmix u_colmix(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( pxl_cen   ),
    .hvis       ( hvis_d    ),
    .blank      ( blank     ),
    .plychg     ( plychg    ),
    .pal_cpu    ( pal_cpu   ),
    .pal_we     ( pal_we    ),
    .cpu_dout   ( cpu_dout  ),
    .palram     ( palram    ),
    .cpu_addr   ( col_addr[10:0] ),
    .fg_pxl     ( fg_pxl    ),
    .bg_pxl     ( bg_pxl    ),
    .obj_pxl    ( obj_pxl   ),
    .lut_addr   ( lut_addr  ),
    .lut_data   ( lut_data  ),
    .prd_addr   ( prd_addr  ),
    .prd_data   ( prd_data  ),
    .cpal_addr  ( cpal_addr ),
    .rpal_data  ( rpal_data ),
    .gpal_data  ( gpal_data ),
    .bpal_data  ( bpal_data ),
    .col_addr   ( col_addr[5:0] ),
    .col_clr    ( col_wr && col_addr[11:10]==0 ),
    .col_sumclr ( col_wr && col_addr[11:10]==1 ),
    .col_dout   ( mix_col   ),
    .col_sum    ( mix_sum   ),
    .red        ( red       ),
    .green      ( green     ),
    .blue       ( blue      ),
    .gfx_en     ( gfx_en    )
);

endmodule
