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
localparam AW = SCROLL ? 10 : 9;

wire [15:0] code, attr;
reg  [ 8:0] hcnt, vscan, vf, buf_addr, hrdout;
reg  [ 8:3] hscan;
reg  [PALW-1:0] cur_pal;
reg  [ 1:0] scan_st, scan_wait;
reg         dr_busy, buf_we, hflip;
reg  [31:0] pxl_data;
wire [ 3:0] cur_pxl;
reg  [ 2:0] buf_cnt;

reg  [ 7:0] row;
reg  [ 8:0] xbase, ybase, col_y;
reg         line_flip, page, complete, line_valid;
wire        restart = SCROLL && hinit;
wire        ram_ready = ram_ok && scan_wait==0;
wire        dr_start = ram_ready && !dr_busy && (!SCROLL || (scan_st==ATTR && !rom_cs));
wire        odd = scan_st==ROW ? row[0] : hscan[3];
wire [ 8:0] offset = odd ? ram_data[24:16] : ram_data[8:0];
wire [ 8:0] start_x = xbase - offset;
wire [ 7:0] screen_y = vdump[7:0] ^ {8{flip}};
wire        last_tile = SCROLL ? hcnt==(xbase[2:0]==0 ? 9'd312 : 9'd320) : hcnt>=9'h158;
wire [ 8:0] write_x = SCROLL && line_flip ? 9'd319 - buf_addr : buf_addr;
wire [ 9:0] wr_addr = {page, write_x};
wire [ 9:0] rd_addr = {~page, hrdout};
wire [PALW+3:0] buf_pxl;

assign ram_addr = SCROLL && scan_st==ROW ? { RAM_MSB[0], 2'b10, 4'd0, row[7:1]   } :
                  SCROLL && scan_st==COL ? { RAM_MSB[0], 2'b11, 6'd0, hscan[8:4] } :
                                           { RAM_MSB[0], 1'b0, vscan[8:3], hscan };
assign { code, attr } = ram_data;
assign cur_pxl  = hflip ? pxl_data[31:28] : pxl_data[3:0];
assign pxl      = SCROLL && !line_valid ? {PALW+4{1'b0}} : buf_pxl;

always @* begin
    hscan  = hcnt[8:3] + (SCROLL ? xbase[8:3] : ~hpos[8:3] + 6'd2);
    hrdout = SCROLL ? hdump : hdump - 9'd5;
    vf     = flip ? vdump-9'd240 : vdump+9'd8;
    vscan  = SCROLL ? col_y : vf + ~vpos;
end

always @(posedge clk, posedge rst) begin
    if(rst) begin
        scan_st    <= IDLE;
        ram_cs     <= 0;
        scan_wait  <= 0;
        page       <= 0;
        complete   <= 0;
        line_valid <= 0;
    end else if( restart ) begin
        page       <= ~page;
        line_valid <= complete;
        complete   <= 0;
        line_flip  <= flip;
        row        <= screen_y;
        xbase      <= -hpos;
        ybase      <= {1'b0,screen_y} - vpos;
        hcnt       <= 0;
        scan_st    <= line_active ? ROW : IDLE;
        ram_cs     <= line_active;
        scan_wait  <= 2'b11;
    end else begin
        scan_wait <= scan_wait >> 1;
        if( SCROLL && buf_we && buf_addr==9'd319 ) complete <= 1;
        case( scan_st )
            IDLE: begin
                hcnt <= 0;
                if( !SCROLL && hinit ) begin
                    scan_st   <= ATTR;
                    ram_cs    <= 1;
                    scan_wait <= 1;
                end
            end
            ROW: if( ram_ready ) begin
                xbase     <= start_x;
                scan_st   <= COL;
                scan_wait <= 2'b11;
            end
            COL: if( ram_ready ) begin
                col_y     <= ybase - offset;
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
        if( SCROLL && scan_st==ROW && ram_ready ) buf_addr <= -{6'd0,start_x[2:0]};
        if( dr_start ) begin
            hflip    <= attr[14];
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
    .AW ( AW     )
) u_buffer(
    // Port 0
    .clk0  ( clk                ),
    .data0 ( {cur_pal, cur_pxl} ),
    .addr0 ( wr_addr[AW-1:0]    ),
    .we0   ( buf_we             ),
    .q0    (                    ),
    // Port 1: readout
    .clk1  ( clk                ),
    .data1 ( {PALW+4{1'b0}}     ),
    .addr1 ( rd_addr[AW-1:0]    ),
    .we1   ( 1'd0               ),
    .q1    ( buf_pxl            )
);

endmodule
