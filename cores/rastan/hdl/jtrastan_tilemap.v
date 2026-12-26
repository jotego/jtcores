/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 2-4-2022 */

// This module implements the pc080sn logic
// The original clock was 26.686MHz/2 = 13.343MHz
// Using 48MHz as basis, the ratio is 1073/3860

module jtrastan_tilemap #( parameter
    RAM_MSB = 0,
    CODEW   = 15,
    PALW    = 7,
    SCROLL  = 1'b0
)(
    input           rst,
    input           clk,
    input           hinit,
    input           line_active,

    input           flip,
    input    [ 8:0] hdump,
    input    [ 8:0] vdump,

    input    [ 8:0] hpos,
    input    [ 8:0] vpos,

    output   [15:2] ram_addr,
    input    [31:0] ram_data,
    input           ram_ok,
    output reg      ram_cs,

    output reg [CODEW+4:2] rom_addr,
    input      [31:0] rom_data,
    input             rom_ok,
    output reg        rom_cs,
    input      [ 7:0] debug_bus,

    output  [PALW+3:0] pxl
);

localparam [1:0] IDLE=0, ATTR=1, ROW=2, COL=3;
localparam [8:0] WIDTH = 9'd320;

wire [15:0] code, attr;
reg  [ 8:0] hcnt, vscan, vf, buf_addr, hrdout;
reg  [ 8:3] hscan;
reg  [PALW-1:0] cur_pal;
reg  [ 1:0] scan_st, scan_wait;
reg         dr_busy, buf_we, hflip;
reg  [31:0] pxl_data;
wire [ 3:0] cur_pxl;
reg  [ 2:0] buf_cnt;

reg         line_flip;
reg  [ 7:0] row;
reg  [ 8:0] hscr, vscr, voff;
wire [ 7:0] nx_row   = vdump[7:0] ^ {8{flip}};
wire [15:1] scr_addr = scan_st==ROW ? { RAM_MSB[0], 2'b10, 4'd0, row   } :
                                      { RAM_MSB[0], 2'b11, 6'd0, hscan };
wire [ 8:0] scr_data = scr_addr[1] ? ram_data[24:16] : ram_data[8:0];
wire [ 8:0] row_x    = hscr - scr_data;
wire [ 8:0] nx_hscr  = line_flip ? -row_x - WIDTH : row_x;
wire [ 8:0] hlast    = hscr[2:0]==0 ? WIDTH-9'd8 : WIDTH;

wire        restart   = SCROLL && hinit;
wire        ram_ready = ram_ok && scan_wait==0;
wire        last_tile = SCROLL ? hcnt==hlast : hcnt>=9'h158;
wire        tile_free = hdump[8:3] > hcnt[8:3];
wire        dr_start  = ram_ready && !dr_busy && (!SCROLL || (scan_st==ATTR && !rom_cs && tile_free));

assign ram_addr = SCROLL && (scan_st==ROW || scan_st==COL) ? scr_addr[15:2] :
                  { RAM_MSB[0], 1'b0, vscan[8:3], hscan }; // 14 bits
assign { code, attr } = ram_data;
assign cur_pxl  = hflip ? pxl_data[31:28] : pxl_data[3:0];

always @* begin
    hscan = hcnt[8:3] + ~hpos[8:3] + 6'd2;
    hrdout = hdump -9'd5;
    vf    = flip ? vdump-9'd240 : vdump+9'd8;
    vscan = vf  + ~vpos;
    if( SCROLL ) begin
        hscan  = (hcnt[8:3] + hscr[8:3]) ^ {6{line_flip}};
        hrdout = hdump;
        vscan  = vscr;
    end
end

always @(posedge clk, posedge rst) begin
    if(rst) begin
        scan_st   <= IDLE;
        ram_cs    <= 0;
        scan_wait <= 0;
    end else if( restart ) begin
        line_flip <= flip;
        row       <= nx_row;
        hscr      <= -hpos;
        voff      <= {1'b0,nx_row} - vpos;
        hcnt      <= 0;
        scan_st   <= line_active ? ROW : IDLE;
        ram_cs    <= line_active;
        scan_wait <= 2'b11;
    end else begin
        scan_wait <= scan_wait >> 1;
        case( scan_st )
            IDLE: begin
                hcnt <= 0;
                if ( hinit ) begin
                    scan_st <= ATTR;
                    ram_cs  <= 1;
                    scan_wait <= 1;
                end
            end
            ROW: if( ram_ready ) begin
                hscr      <= nx_hscr;
                scan_st   <= COL;
                scan_wait <= 2'b11;
            end
            COL: if( ram_ready ) begin
                vscr      <= voff - scr_data;
                scan_st   <= ATTR;
                scan_wait <= 2'b11;
            end
            ATTR: if( dr_start ) begin
                scan_wait <= SCROLL ? 2'b11 : 2'b01;
                hcnt[8:3] <= hcnt[8:3] + 6'd1;
                if( last_tile ) begin
                    scan_st <= IDLE;
                    ram_cs  <= 0;
                end else if( SCROLL ) scan_st <= COL;
            end
        endcase
    end
end

always @(posedge clk, posedge rst) begin
    if(rst) begin
        dr_busy <= 0;
        cur_pal <= 0;
        buf_we  <= 0;
        rom_cs  <= 0;
    end else if( restart ) begin
        dr_busy <= 0;
        buf_we  <= 0;
        rom_cs  <= rom_cs && !rom_ok;
    end else begin
        if( SCROLL && !dr_busy && rom_cs && rom_ok ) rom_cs <= 0;
        if( !SCROLL && scan_st==IDLE && !dr_busy ) buf_addr <= { 6'd0, hpos[2:0] };
        if( SCROLL && scan_st==ROW && ram_ready ) buf_addr <= -{6'd0,nx_hscr[2:0]};
        if( dr_start ) begin
            hflip    <= attr[14] ^ (SCROLL && line_flip);
            cur_pal  <= attr[PALW-1:0];
            rom_addr <= { code[CODEW-1:0], vscan[2:0]^{3{attr[15]}} };
            rom_cs   <= 1;
            dr_busy  <= 1;
            buf_cnt  <= 3'd7;
        end
        if( dr_busy ) begin
            if( rom_ok && !buf_we ) begin
                pxl_data <= {
                    rom_data[27:24], rom_data[31:28],
                    rom_data[19:16], rom_data[23:20],
                    rom_data[11: 8], rom_data[15:12],
                    rom_data[ 3: 0], rom_data[ 7: 4] };
                buf_we   <= 1;
                rom_cs   <= 0;
            end
            if( buf_we ) begin
                buf_addr <= buf_addr + 1'd1;
                buf_cnt <= buf_cnt - 3'd1;
                pxl_data <= hflip ? pxl_data<<4 : pxl_data>>4;
                if( buf_cnt==0 ) begin
                    buf_we <= 0;
                    dr_busy <= 0;
                end
            end
        end
    end
end

jtframe_dual_ram #(
    .DW ( PALW+4 ),
    .AW ( 9      )  // 320 points
) u_buffer(
    // Port 0
    .clk0   ( clk       ),
    .data0  ( {cur_pal, cur_pxl } ),
    .addr0  ( buf_addr  ),
    .we0    ( buf_we    ),
    .q0     (           ),
    // Port 1: readout
    .clk1   ( clk       ),
    .data1  (           ),
    .addr1  ( hrdout    ),
    .we1    ( 1'd0      ),
    .q1     ( pxl       )
);


endmodule
