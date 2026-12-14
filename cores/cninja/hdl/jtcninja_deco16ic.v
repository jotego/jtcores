/*  This file is part of JTCORES. GPLv3. See jtcninja_game.v header.

    jtcninja_deco16ic - Data East deco16ic tile generator (custom chips 55/56/74).

    One chip = two playfields. Per MAME (deco16ic.cpp device_start) the chip owns
    its own state, so it is modelled here:
        m_pf1_data     0x2000 bytes -> u_pf1 (AW=12)
        m_pf2_data     0x2000 bytes -> u_pf2
        m_pf12_control 0x10   bytes -> u_mmr (jtdeco16ic_mmr, cfg/mmr.yaml)

    MMRSEEK / SIMFILE* only matter for NOMAIN scene replay: with the CPU tied
    off nothing writes this state, so it is restored from the captured scene.

    Control register map (16-bit words, deco16ic::pf_control_w):
        [1]/[2] pf1 scroll X/Y      [3]/[4] pf2 scroll X/Y
        [5] control0: pf1 = low byte, pf2 = high byte
        [6] control1: pf1 = low byte, pf2 = high byte
        [7] bank register -> the driver's bank callback (bank_ctl output)

    pfN_pswap / pfN_rowmajor describe how the gfx ROM was packed by the download,
    not chip behaviour, so they are per-playfield board inputs.
*/
module jtcninja_deco16ic #(
    parameter SIMFILE1 = "",    // scene-replay preload for the pf1 RAM
              SIMFILE2 = "",    // ... and pf2
              SIMFILRS = "",    // ... and the row/column scroll table
              MMRSEEK  = 0,     // control registers: offset inside rest.bin
              MMRFILE  = "rest.bin",
              COLS     = 34,
              HLAST    = 375,
              PFAW     = 12,
              RSAW     = 10,
              BANKW    = 1,
              ENDIAN   = 1,
    parameter [9:0] SCREEN_WIDTH = 0,
    parameter FORCE_ENABLE = 0
)(
    input             rst,
    input             clk,
    input             pxl_cen,
    input      [ 1:0] render_en,
    input             hs,
    input      [ 8:0] vdump,
    input      [ 8:0] hdump,
    input             flip,
    input             fullheight,     // DECO_64x64 (both maps 64 rows)
    input      [15:0] scrollx_offset,

    // CPU side. The board decodes the selects and passes a word offset, the
    // same shape as deco16ic::pf1_data_w(offset)/pf_control_w(offset).
    input  [PFAW-1:0] cpu_addr,
    input      [15:0] cpu_dout,
    input      [ 1:0] pf1_we,
    input      [ 1:0] pf2_we,
    input      [ 2:0] ctrl_addr,
    input             ctrl_cs,
    input             cpu_rnw,
    input      [ 1:0] cpu_dsn,
    output     [15:0] ctrl_dout,
    output            flip_ctl, pf2_enabled,
    output     [15:0] pf1_dout,
    output     [15:0] pf2_dout,
    output     [15:0] bank_ctl,       // control[7] -> board bank callback

    // gfx packing + bank (board/download properties)
    input             pf1_pswap,
    input             pf2_pswap,
    input             pf1_rowmajor,
    input             pf2_rowmajor,
    input      [ 2:0] pf1_bank,
    input      [ 2:0] pf2_bank,

    // row/column scroll table. pf_update() hands the chip one pointer per
    // playfield; rs_split says whether those are two distinct tables (the
    // playfield then selects the half) or the same one, as on darkseal.
    input             rs_split,
    input      [RSAW:0] rs_addr,
    input      [ 1:0] rs_we,
    output     [15:0] rs_dout,

    output     [ 7:0] pf1_pxl,
    output     [ 7:0] pf2_pxl,

    output            pf1_romcs,
    output [BANKW+18:2] pf1_roma,
    input      [31:0] pf1_romdata,
    input             pf1_romok,
    output            pf2_romcs,
    output [BANKW+18:2] pf2_roma,
    input      [31:0] pf2_romdata,
    input             pf2_romok,

    // register dump / peek
    input      [ 3:0] ioctl_addr,
    output     [ 7:0] ioctl_din,
    input      [ 7:0] debug_bus,
    output     [ 7:0] st_dout
);

// ---- m_pf12_control ----
wire [15:0] pf1_scrollx, pf1_scrolly, pf2_scrollx, pf2_scrolly;
wire [ 7:0] pf1_ctrl0, pf2_ctrl0, pf1_ctrl1, pf2_ctrl1;
wire [15:0] control;
wire [15:0] ctrl_regs [0:7];
wire        pf1_enabled = FORCE_ENABLE || pf1_ctrl0[7];

assign ctrl_regs[0] = control;
assign ctrl_regs[1] = pf1_scrollx;
assign ctrl_regs[2] = pf1_scrolly;
assign ctrl_regs[3] = pf2_scrollx;
assign ctrl_regs[4] = pf2_scrolly;
assign ctrl_regs[5] = {pf2_ctrl0, pf1_ctrl0};
assign ctrl_regs[6] = {pf2_ctrl1, pf1_ctrl1};
assign ctrl_regs[7] = bank_ctl;
assign ctrl_dout = ctrl_regs[ctrl_addr];
assign flip_ctl = control[7];
assign pf2_enabled = FORCE_ENABLE || pf2_ctrl0[7];

jtdeco16ic_mmr #(
    .SIMFILE ( MMRFILE ),
    .SEEK    ( MMRSEEK )
) u_mmr(
    .rst         ( rst         ),
    .clk         ( clk         ),

    .cs          ( ctrl_cs     ),
    .addr        ( ctrl_addr   ),
    .rnw         ( cpu_rnw     ),
    .din         ( cpu_dout    ),
    .dsn         ( cpu_dsn     ),

    .control     ( control     ),
    .pf1_scrollx ( pf1_scrollx ),
    .pf1_scrolly ( pf1_scrolly ),
    .pf2_scrollx ( pf2_scrollx ),
    .pf2_scrolly ( pf2_scrolly ),
    .pf1_ctrl0   ( pf1_ctrl0   ),
    .pf2_ctrl0   ( pf2_ctrl0   ),
    .pf1_ctrl1   ( pf1_ctrl1   ),
    .pf2_ctrl1   ( pf2_ctrl1   ),
    .bank_ctl    ( bank_ctl    ),

    .ioctl_addr  ( ioctl_addr  ),
    .ioctl_din   ( ioctl_din   ),
    .debug_bus   ( debug_bus   ),
    .st_dout     ( st_dout     )
);

// ---- m_pf1_data / m_pf2_data ----
wire [11:0] tile_addr;
wire [15:0] pf1_vq, pf2_vq;

jtframe_dual_ram16 #(
    .AW      ( PFAW     ),
    .ENDIAN  ( ENDIAN   ),
    .SIMFILE ( SIMFILE1 )
) u_pf1(
    .clk0  ( clk                                               ),
    .addr0 ( cpu_addr                                          ),
    .data0 ( cpu_dout                                          ),
    .we0   ( pf1_we                                            ),
    .q0    ( pf1_dout                                          ),
    .clk1  ( clk                                               ),
    .addr1 ( render_en[0] ? tile_addr[PFAW-1:0] : {PFAW{1'b0}} ),
    .data1 ( 16'd0                                             ),
    .we1   ( 2'b0                                              ),
    .q1    ( pf1_vq                                            )
);

jtframe_dual_ram16 #(
    .AW      ( PFAW     ),
    .ENDIAN  ( ENDIAN   ),
    .SIMFILE ( SIMFILE2 )
) u_pf2(
    .clk0  ( clk                                               ),
    .addr0 ( cpu_addr                                          ),
    .data0 ( cpu_dout                                          ),
    .we0   ( pf2_we                                            ),
    .q0    ( pf2_dout                                          ),
    .clk1  ( clk                                               ),
    .addr1 ( render_en[1] ? tile_addr[PFAW-1:0] : {PFAW{1'b0}} ),
    .data1 ( 16'd0                                             ),
    .we1   ( 2'b0                                              ),
    .q1    ( pf2_vq                                            )
);

wire [RSAW:0] rs_rda;
wire [15:0] rs_q;

jtframe_dual_ram16 #(
    .AW      ( RSAW+1  ),
    .ENDIAN  ( ENDIAN  ),
    .SIMFILE ( SIMFILRS )
) u_rs(
    .clk0  ( clk      ),
    .addr0 ( rs_addr  ),
    .data0 ( cpu_dout ),
    .we0   ( rs_we    ),
    .q0    ( rs_dout  ),
    .clk1  ( clk      ),
    .addr1 ( rs_rda   ),
    .data1 ( 16'd0    ),
    .we1   ( 2'b0     ),
    .q1    ( rs_q     )
);

reg         slot, hs_l;
wire        line_start = hs_l & ~hs;
wire        reverse_x  = flip && SCREEN_WIDTH != 0;
wire [ 8:0] vr         = flip ? 9'd255 - vdump : vdump;
wire [ 9:0] xoffset    = scrollx_offset[9:0] + (reverse_x ? SCREEN_WIDTH-10'd1 : 10'd0);

wire        pf1_row, pf2_row, pf1_col, pf2_col;
wire [ 9:0] pf1_x, pf2_x;
wire        issue_row = slot ? pf2_row : pf1_row;
wire        issue_col = slot ? pf2_col : pf1_col;
wire [ 9:0] scrolly   = slot ? pf2_scrolly[9:0] : pf1_scrolly[9:0];

reg         scroll_addr_valid, scroll_addr_row;
reg  [ 9:0] base_y;
wire [ 6:0] scroll_style = slot ? pf1_ctrl0[6:0] : pf2_ctrl0[6:0];
wire [ 7:5] scroll_mode  = slot ? pf1_ctrl1[7:5] : pf2_ctrl1[7:5];
wire [ 9:0] scroll_x     = slot ? pf1_scrollx[9:0] : pf2_scrollx[9:0];
wire [ 9:0] column_x     = slot ? pf1_x : pf2_x;
wire        tile16       = ~scroll_mode[7];
wire [ 9:0] ymask        = {fullheight & tile16, fullheight | tile16, 8'hff};
wire [ 9:0] row_index    = (base_y & ymask) >> scroll_style[6:3];
wire [ 5:0] col_index    = column_x[8:3] >> scroll_style[2:0];
wire [10:0] scroll_index = scroll_addr_row ? {1'b0, row_index} : {5'h8, col_index};

assign rs_rda = {~slot & rs_split, scroll_index[RSAW-1:0]};

reg         scroll_data_valid, scroll_data_row, scroll_en;
reg  [ 9:0] scroll_base;
wire [ 9:0] map_coord = scroll_base + (scroll_en ? rs_q[9:0] : 10'd0);
wire        row_ready = scroll_data_valid && scroll_data_row;

reg         tile_addr_valid;
reg  [ 9:0] map_y;
wire [ 5:0] tcol = tile16 ? column_x[9:4] : column_x[8:3];
wire [ 5:0] trow = tile16 ? map_y[9:4] : map_y[8:3];
wire        top_row = fullheight & trow[5];

assign tile_addr = tile16 ? {top_row, tcol[5], trow[4:0], tcol[4:0]} :
                            {top_row, trow[4:0], tcol};

reg             tile_data_valid, tile_size16, left_half;
reg      [ 3:0] subrow;
wire     [15:0] tile_data = slot ? pf2_vq : pf1_vq;
wire     [ 1:0] flip_en   = slot ? pf2_ctrl1[1:0] : pf1_ctrl1[1:0];
wire [BANKW-1:0] bank     = slot ? pf2_bank[BANKW-1:0] : pf1_bank[BANKW-1:0];
wire            rowmajor = slot ? pf2_rowmajor : pf1_rowmajor;
wire            tfx      = tile_data[15] & flip_en[0];
wire            tfy      = tile_data[15] & flip_en[1];
wire     [ 3:0] rom_row  = subrow ^ {4{tfy}};
wire            rom_half = left_half ^ tfx;
wire     [ 4:0] word16   = rowmajor ? {rom_row, rom_half} : {rom_half, rom_row};
wire     [ 4:0] attr     = {tile_data[15] & ~|flip_en, tile_data[14:12], tfx};
wire [BANKW+18:2] roma   = tile_size16 ? {bank, tile_data[11:0], word16} :
                                                {2'b0, bank, tile_data[11:0], rom_row[2:0]};

always @(posedge clk, posedge rst) begin
    if( rst ) begin
        slot              <= 0;
        hs_l              <= 0;
        scroll_addr_valid <= 0;
        scroll_data_valid <= 0;
        tile_addr_valid   <= 0;
        tile_data_valid   <= 0;
    end else begin
        slot              <= ~slot;
        hs_l              <= hs;
        scroll_addr_valid <= !line_start && (issue_row || issue_col);
        scroll_data_valid <= !line_start && scroll_addr_valid;
        tile_addr_valid   <= !line_start && scroll_data_valid && !scroll_data_row;
        tile_data_valid   <= !line_start && tile_addr_valid;
    end
end

always @(posedge clk) begin
    scroll_addr_row <= issue_row;
    base_y          <= scrolly + {1'b0, vr};
    scroll_data_row <= scroll_addr_row;
    scroll_en       <= scroll_addr_row ? scroll_mode[6] : scroll_mode[5];
    scroll_base     <= scroll_addr_row ? scroll_x + xoffset : base_y;
    map_y           <= map_coord;
    tile_size16     <= tile16;
    subrow          <= map_y[3:0];
    left_half       <= ~column_x[3];
end

jtcninja_deco16 #(
    .BANKW ( BANKW ),
    .COLS  ( COLS  ),
    .HLAST ( HLAST )
) u_pf1_gen(
    .rst        ( rst                    ),
    .clk        ( clk                    ),
    .pxl_cen    ( pxl_cen                ),
    .hdump      ( hdump                  ),
    .line_start ( line_start             ),
    .reverse_x  ( reverse_x              ),
    .en         ( pf1_enabled            ),
    .render_en  ( render_en[0]           ),
    .pswap      ( pf1_pswap              ),
    .tile16     ( ~pf1_ctrl1[7]          ),
    .slot       ( ~slot                  ),
    .want_row   ( pf1_row                ),
    .want_col   ( pf1_col                ),
    .src_x      ( pf1_x                  ),
    .row_ready  ( row_ready & ~slot      ),
    .row_x      ( map_coord              ),
    .tile_ready ( tile_data_valid & ~slot ),
    .tile_attr  ( attr                   ),
    .tile_roma  ( roma                   ),
    .rom_cs     ( pf1_romcs              ),
    .rom_addr   ( pf1_roma               ),
    .rom_data   ( pf1_romdata            ),
    .rom_ok     ( pf1_romok              ),
    .pxl        ( pf1_pxl                )
);

jtcninja_deco16 #(
    .BANKW ( BANKW ),
    .COLS  ( COLS  ),
    .HLAST ( HLAST )
) u_pf2_gen(
    .rst        ( rst                    ),
    .clk        ( clk                    ),
    .pxl_cen    ( pxl_cen                ),
    .hdump      ( hdump                  ),
    .line_start ( line_start             ),
    .reverse_x  ( reverse_x              ),
    .en         ( pf2_enabled            ),
    .render_en  ( render_en[1]           ),
    .pswap      ( pf2_pswap              ),
    .tile16     ( ~pf2_ctrl1[7]          ),
    .slot       ( slot                   ),
    .want_row   ( pf2_row                ),
    .want_col   ( pf2_col                ),
    .src_x      ( pf2_x                  ),
    .row_ready  ( row_ready & slot       ),
    .row_x      ( map_coord              ),
    .tile_ready ( tile_data_valid & slot ),
    .tile_attr  ( attr                   ),
    .tile_roma  ( roma                   ),
    .rom_cs     ( pf2_romcs              ),
    .rom_addr   ( pf2_roma               ),
    .rom_data   ( pf2_romdata            ),
    .rom_ok     ( pf2_romok              ),
    .pxl        ( pf2_pxl                )
);

endmodule
