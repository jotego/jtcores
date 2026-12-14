/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module pc080sn #(
    parameter CODEW = 15,
    parameter PALW  = 7
)(
    input                   rst,
    input                   clk,
    input                   pxl_cen,
    input                   hinit, pxl_start,
    input                   line_active,
    input                   flip,
    input          [ 8:0]   vdump,
    input          [ 8:0]   bg_hoff, bg_voff, fg_hoff, fg_voff,

    output reg     [15:2]   ram_addr,
    output reg              ram_cs,
    input          [31:0]   ram_data,
    input                   ram_ok,

    output reg [CODEW+4:2]  rom_addr,
    output reg              rom_cs,
    input          [31:0]   rom_data,
    input                   rom_ok,

    output     [PALW+3:0]   bg_pxl, fg_pxl
);

localparam [2:0] IDLE=0, HSCROLL=1, VSCROLL=2, TILEATTR=3, TILEROM=4;

reg  [ 2:0] st;
reg         fg, flip_l, ram_wait, ram_drop, rom_drop, rom_fg;
reg  [ 7:0] vcntr;
reg  [ 5:0] hcnt;
reg  [ 8:0] hoff[0:1], voff[0:1], hscroll[0:1], vscroll;
reg  [31:0] tileattr;
reg  [ 8:0] ybase;
reg         active;
reg  [PALW-1:0] rom_pal;
reg         rom_hflip, ram_addr_lsb;
wire [ 1:0] full;
wire [PALW+3:0] pxl[0:1];

// Raki sheet 3, FG/BG offset mux and tile attribute address generator
wire [ 8:0] muxed_hoff = hoff[fg];
wire [ 8:0] muxed_voff = voff[fg];
wire [ 8:0] scroll_data = ram_addr_lsb ? ram_data[24:16] : ram_data[8:0];
wire [ 8:0] row_x = flip_l ? muxed_hoff + scroll_data : muxed_hoff - scroll_data;
wire [ 8:0] scrolled_x = hscroll[fg] + {hcnt,3'd0};
wire [ 8:0] scrolled_y = ybase - scroll_data;
wire [ 5:0] column = scrolled_x[8:3] ^ {6{flip_l}};
wire [ 2:0] scrolled_hpixel = scrolled_x[2:0];
wire [ 2:0] scrolled_tileline = vscroll[2:0] ^ {3{tileattr[15]}};
wire [15:1] hscroll_addr  = { fg, 2'b10, 4'd0, vcntr };
wire [15:1] vscroll_addr  = { fg, 2'b11, 6'd0, column };
wire [15:2] tileattr_addr = { fg, 1'b0, vscroll[8:3], column };
wire [15:1] sa = st==HSCROLL ? hscroll_addr :
                 st==VSCROLL ? vscroll_addr : {tileattr_addr,1'b0};

wire ram_req = st==HSCROLL || st==VSCROLL || st==TILEATTR;
wire ram_done = ram_cs && !ram_wait && ram_ok;
wire last = hcnt==6'd40 || (hcnt==6'd39 && hscroll[0][2:0]==0 && hscroll[1][2:0]==0);
wire skip = hcnt==6'd40 && scrolled_hpixel==0;
wire rom_req = st==TILEROM && !rom_cs && !full[fg];
wire rom_done = rom_cs && rom_ok && !rom_drop;

always @(posedge clk) ybase <= {1'b0,vcntr} - muxed_voff;

assign bg_pxl = pxl[0];
assign fg_pxl = pxl[1];

always @(posedge clk, posedge rst) begin
    if( rst ) begin
        ram_cs   <= 0;
        ram_wait <= 0;
        ram_drop <= 0;
    end else begin
        ram_wait <= 0;
        if( ram_done ) ram_cs <= 0;
        if( hinit ) begin
            ram_drop <= 1;
        end else if( ram_req && !ram_cs && !(st==VSCROLL && skip) ) begin
            {ram_addr,ram_addr_lsb} <= sa;
            ram_cs   <= 1;
            ram_wait <= 1;
            ram_drop <= 0;
        end
    end
end

always @(posedge clk, posedge rst) begin
    if( rst ) begin
        st <= IDLE;
        active <= 0;
    end else if( hinit ) begin
        st       <= line_active ? HSCROLL : IDLE;
        active   <= line_active;
        fg       <= 0;
        hcnt     <= 0;
        vcntr    <= vdump[7:0] ^ {8{flip}};
        flip_l   <= flip;
        hoff[0]  <= flip ? bg_hoff - 9'd320 : -bg_hoff;
        hoff[1]  <= flip ? fg_hoff - 9'd320 : -fg_hoff;
        voff[0]  <= bg_voff;
        voff[1]  <= fg_voff;
    end else if( ram_done && !ram_drop ) begin
        case( st )
            HSCROLL: begin
                hscroll[fg] <= row_x;
                fg <= ~fg;
                if( fg ) st <= VSCROLL;
            end
            VSCROLL: begin
                vscroll <= scrolled_y;
                st      <= TILEATTR;
            end
            TILEATTR: begin
                tileattr <= ram_data;
                st       <= TILEROM;
            end
            default: st <= IDLE;
        endcase
    end else if( rom_req || (st==VSCROLL && skip) ) begin
        fg <= ~fg;
        if( fg ) hcnt <= hcnt + 1'd1;
        st <= fg && last ? IDLE : VSCROLL;
    end
end

// Raki sheet 2, tile ROM address latch and FG/BG pixel shift registers
always @(posedge clk, posedge rst) begin
    if( rst ) begin
        rom_cs   <= 0;
        rom_drop <= 0;
    end else begin
        if( rom_cs && rom_ok ) rom_cs <= 0;
        if( hinit ) begin
            rom_drop <= 1;
        end else if( rom_req ) begin
            rom_addr  <= {tileattr[CODEW+15:16],scrolled_tileline};
            rom_pal   <= tileattr[PALW-1:0];
            rom_hflip <= tileattr[14] ^ flip_l;
            rom_fg    <= fg;
            rom_cs    <= 1;
            rom_drop  <= 0;
        end
    end
end

wire [31:0] pixels = rom_hflip ?
    { rom_data[ 7: 0], rom_data[15: 8], rom_data[23:16], rom_data[31:24] } :
    { rom_data[27:24], rom_data[31:28], rom_data[19:16], rom_data[23:20],
      rom_data[11: 8], rom_data[15:12], rom_data[ 3: 0], rom_data[ 7: 4] };

genvar i;
generate
    for( i=0; i<2; i=i+1 ) begin : g_layer
        (* ramstyle = "MLAB, no_rw_check" *) reg [PALW+31:0] fifo[0:3];
        reg  [PALW+31:0] head;
        reg  [PALW-1:0] pal;
        reg  [31:0] shift;
        reg  [ 2:0] wr, rd, left;
        reg         valid, draw;
        wire        push = rom_done && rom_fg==i;
        wire        load = draw && pxl_cen && left==0;
        wire        pop  = load && valid;

        assign full[i] = wr=={~rd[2],rd[1:0]};
        assign pxl[i]  = {pal,shift[3:0]};

        always @(posedge clk) begin
            if( push ) fifo[wr[1:0]] <= {rom_pal,pixels};
            head <= fifo[rd[1:0]];
        end

        always @(posedge clk, posedge rst) begin
            if( rst ) begin
                wr    <= 0;
                rd    <= 0;
                valid <= 0;
            end else if( hinit ) begin
                wr    <= 0;
                rd    <= 0;
                valid <= 0;
            end else begin
                if( push ) wr <= wr + 1'd1;
                if( pop  ) rd <= rd + 1'd1;
                valid <= wr!=rd && !pop;
            end
        end

        always @(posedge clk, posedge rst) begin
            if( rst ) begin
                draw <= 0;
            end else if( hinit ) begin
                draw <= 0;
            end else if( pxl_start ) begin
                draw <= active;
                left <= ~hscroll[i][2:0];
            end else if( draw && pxl_cen ) begin
                left <= left - 1'd1;
                if( left==0 && !valid ) draw <= 0;
            end
        end

        always @(posedge clk) begin
            if( !draw || (load && !valid) )
                {pal,shift} <= 0;
            else if( pop )
                {pal,shift} <= head;
            else if( pxl_cen )
                shift <= shift >> 4;
        end
    end
endgenerate

endmodule
