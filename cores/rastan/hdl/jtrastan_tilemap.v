/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 2-4-2022 */

// PC080SN single tilemap layer (64x64 tiles, 8x8 pixels, 4bpp)
// Master XTAL 26.686 MHz: PC080SN clock 13.343 MHz (/2), dot clock 6.6715 MHz (/4)

module jtrastan_tilemap #( parameter
    RAM_MSB  = 0
)(
    input           rst,
    input           clk,

    input           flip,
    input    [ 8:0] hdump,
    input    [ 8:0] vdump,

    input    [ 8:0] hpos,
    input    [ 8:0] vpos,

    // PC080SN tilemap VRAM interface
    output   [15:2] ram_addr,
    input    [31:0] ram_data,
    input           ram_ok,
    output reg      ram_cs,

    output reg [19:2] rom_addr,
    input      [31:0] rom_data,
    input             rom_ok,
    output reg        rom_cs,
    input      [ 7:0] debug_bus,

    output  [10:0]  pxl
);

wire        hinit, dr_start;
wire [15:0] code, attr;
wire [ 8:0] hpos_flip;
wire [ 2:0] buf_init;
reg  [ 8:0] hcnt, vscan, vf, vty, buf_addr, hrdout;
reg  [ 8:3] hscan;
reg  [ 6:0] cur_pal;
reg         scan_st, scan_wait, dr_busy, buf_we, hflip;
reg  [31:0] pxl_data;
wire [ 3:0] cur_pxl;
reg  [ 2:0] buf_cnt;

assign hinit     = hdump==(9'd320+9'd60);
assign hpos_flip = 9'd336 - hpos;
assign buf_init  = flip ? hpos_flip[2:0] : hpos[2:0];
assign ram_addr  = { RAM_MSB[0], 1'b0, vscan[8:3], hscan }; // 14 bits
assign dr_start  = ram_ok && !dr_busy && !scan_wait;
assign { code, attr } = ram_data;
assign cur_pxl   = hflip ? pxl_data[31:28] : pxl_data[3:0];

always @* begin
    hscan  = flip ? (hpos_flip[8:3] - hcnt[8:3]) : (hcnt[8:3] + ~hpos[8:3] + 6'd2);
    hrdout = hdump - 9'd5;
    vf     = flip ? (9'd249 - vdump) : (vdump + 9'd8);
    vty    = vf + ~vpos;
    vscan  = { vty[8:3], vty[2:0] ^ {3{flip}} };
end

always @(posedge clk, posedge rst) begin
    if(rst) begin
        scan_st   <= 1'b0;
        ram_cs    <= 1'b0;
        scan_wait <= 1'b0;
        hcnt      <= 9'd0;
    end else begin
        scan_wait <= 1'b0;
        case( scan_st )
            1'b0: begin
                hcnt <= 9'd0;
                if ( hinit ) begin
                    scan_st   <= 1'b1;
                    ram_cs    <= 1'b1;
                    scan_wait <= 1'b1;
                end
            end
            1'b1: if( dr_start ) begin
                scan_wait <= 1'b1;
                hcnt[8:3] <= hcnt[8:3] + 6'd1;
                if( hcnt >= 9'h158 ) begin
                    scan_st <= 1'b0;
                    ram_cs  <= 1'b0;
                end
            end
        endcase
    end
end

always @(posedge clk, posedge rst) begin
    if(rst) begin
        dr_busy  <= 1'b0;
        cur_pal  <= 7'd0;
        buf_we   <= 1'b0;
        rom_cs   <= 1'b0;
        rom_addr <= 18'd0;
        buf_addr <= 9'd0;
        buf_cnt  <= 3'd0;
        hflip    <= 1'b0;
        pxl_data <= 32'd0;
    end else begin
        if( scan_st==1'b0 && !dr_busy ) buf_addr <= { 6'd0, buf_init };
        if( dr_start ) begin
            hflip    <= attr[14] ^ flip;
            cur_pal  <= attr[6:0];
            rom_addr <= { 1'b0, code[13:0], vscan[2:0]^{3{attr[15]^flip}} };
            rom_cs   <= 1'b1;
            dr_busy  <= 1'b1;
            buf_cnt  <= 3'd7;
        end
        if( dr_busy ) begin
            if( rom_ok && !buf_we ) begin
                pxl_data <= {
                    rom_data[27:24], rom_data[31:28],
                    rom_data[19:16], rom_data[23:20],
                    rom_data[11: 8], rom_data[15:12],
                    rom_data[ 3: 0], rom_data[ 7: 4] };
                buf_we   <= 1'b1;
                rom_cs   <= 1'b0;
            end
            if( buf_we ) begin
                buf_addr <= buf_addr + 9'd1;
                buf_cnt  <= buf_cnt - 3'd1;
                pxl_data <= hflip ? pxl_data<<4 : pxl_data>>4;
                if( buf_cnt==3'd0 ) begin
                    buf_we  <= 1'b0;
                    dr_busy <= 1'b0;
                end
            end
        end
    end
end

jtframe_dual_ram #(
    .DW (4+7    ),
    .AW ( 9     )  // 320 points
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
