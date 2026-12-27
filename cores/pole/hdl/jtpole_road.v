/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Road generator, sheets 11B, 12B and 13A. See doc/video.md

module jtpole_road #(parameter
    [8:0] HNEXT = 9'd300    // H count where vdump moves to the next line
)(
    input             rst,
    input             clk,
    input             pxl_cen,

    input      [ 8:0] hdump,
    input      [ 8:0] hpos,     // screen column being sent to the mixer
    input      [ 7:0] vdump,
    input      [11:0] rvp,

    // road RAM, shared with the alpha layer during the picture
    output reg        ram_cs,   // requests the RAM port
    output reg [10:0] ram_addr,
    input      [15:0] ram_data,

    // vertical position PROMs 2D, 2C, 2B
    output     [ 7:0] vpos_addr,
    input      [ 3:0] vpos0_data,
    input      [ 3:0] vpos1_data,
    input      [ 3:0] vpos2_data,

    // ROMs 2L, 2M, 2N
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

    output     [ 9:0] pxl,      // 4L address
    output reg [ 7:0] misses    // road rows not complete at the swap (saturates)
);

// RAM read slots, after vdump has moved to the new line
localparam [8:0] RD_PAL  = HNEXT+9'd20,
                 RD_HOFS = HNEXT+9'd24,
                 PSTART  = HNEXT+9'd40,
                 FSTART  = HNEXT+9'd1;  // the next row starts to load
// clocks between a ROM address change and the first ok sample, for every
// chunk, cache hits included. The simulation can make it longer to test the
// loader throughput: -d POLE_ROAD_OKDLY=n
`ifdef POLE_ROAD_OKDLY
localparam [5:0] OKDLY = `POLE_ROAD_OKDLY;
`else
localparam [5:0] OKDLY = 1;
`endif

wire [22:0] buf_dout;
wire [12:0] rom_addr;
wire [11:0] mvp, ysum;
wire [ 7:0] vnext;
wire [ 6:0] chunk;
wire [ 1:0] step;
wire        romen_n, ok, last, swap_n, swap, fdone;
reg  [22:0] buf_din;
reg  [ 9:0] p, hofs;
reg  [ 7:0] b1, b2;
reg  [ 6:0] frow;
reg  [ 5:0] fcnt, fwait, r, buf_waddr;
reg  [ 3:0] rpal;
reg         carin, fon, flate, fnew, buf_we, swap_nl;

assign vpos_addr  = vdump;
assign mvp        = { vpos2_data, vpos1_data, vpos0_data };
assign ysum       = mvp + rvp;
assign vnext      = vdump + 8'd1;
assign chunk      = p[9:3] + 7'd1;  // the next chunk
assign romen_n    = chunk[6];
// row loader
assign rom_addr   = { frow, fcnt };
assign road0_addr = rom_addr;
assign road1_addr = rom_addr;
assign road2_addr = { rom_addr[12] | rom_addr[11], rom_addr[10:0] };
// cs is high only while a row loads. The road is only visible in the bottom
// half, so the SDRAM is free elsewhere
assign road0_cs   = fon;
assign road1_cs   = fon;
assign road2_cs   = fon;
assign ok         = road0_ok & road1_ok & road2_ok;
assign fdone      = fon && ok && fwait==0;  // the current chunk is ready
assign swap_n     = hdump!=HNEXT;
assign swap       = !swap_n && swap_nl;
assign step       = { b2[7], b1[7] };
assign last       = p[2:0]==7;
assign pxl        = { rpal, r };

always @* begin
    ram_cs   = hdump==RD_PAL || hdump==RD_PAL+9'd1 || hdump==RD_HOFS || hdump==RD_HOFS+9'd1;
    ram_addr = hdump[8:2]==RD_PAL[8:2] ? { 2'd0, ysum[11:3] } : { 4'b0111, vdump[6:0] };
end

// Loads row vnext of ROMs 2L/2M/2N while row vdump is shown. A row still
// loading at the swap stops writing to the buffer, but the chunk requested to
// the SDRAM keeps cs and its address until ok. The next row starts after it
always @(posedge clk) begin
    if( rst ) begin
        fcnt    <= 0;
        frow    <= 0;
        fon     <= 0;
        flate   <= 0;
        fnew    <= 0;
        fwait   <= 0;
        buf_we  <= 0;
        swap_nl <= 1;
        misses  <= 0;
    end else begin
        buf_we  <= 0;
        swap_nl <= swap_n;
        if( pxl_cen && hdump==FSTART ) fnew <= 1;
        if( swap && fon && !flate ) begin
            flate <= 1;     // the buffers swap now: a late row stops here
            // some chunks keep the data of two lines before
            if( misses!=8'hff ) misses <= misses + 8'd1;
        end
        if( fon ) begin
            if( fwait!=0 ) fwait <= fwait - 6'd1;
            if( fdone ) begin
                buf_we <= !flate && !swap;
                fcnt   <= fcnt + 6'd1;
                fwait  <= OKDLY;
                if( fcnt==6'h3f || flate || swap ) begin
                    fon   <= 0;
                    flate <= 0;
                end
            end
        end else if( fnew ) begin
            fnew  <= 0;
            fcnt  <= 0;
            frow  <= vnext[6:0];
            fon   <= vnext[7];
            fwait <= OKDLY;
        end
    end
end

always @(posedge clk) if( fdone ) begin
    buf_waddr <= fcnt;
    buf_din   <= { road0_data[7], road0_data[5:0], road1_data, road2_data };
end

always @(posedge clk) begin
    if( rst ) begin
        p     <= 0;
        hofs  <= 0;
        rpal  <= 0;
        r     <= 0;
        carin <= 0;
        b1    <= 0;
        b2    <= 0;
    end else if( pxl_cen ) begin
        if( hdump==RD_PAL+9'd1  ) rpal <= ram_data[3:0];
        if( hdump==RD_HOFS+9'd1 ) hofs <= ram_data[9:0];
        // p = hofs + x for every column x of the next line. At PSTART, hpos
        // still counts columns of the current line: x = hpos-384
        p <= hdump==PSTART ? hofs + {1'b0,hpos} - 10'd383 : p + 10'd1;
        if( last ) begin
            if( romen_n ) begin
                r     <= 6'h3f;
                carin <= 1;
                b1    <= 0;
                b2    <= 0;
            end else begin
                { carin, r, b1, b2 } <= buf_dout;
            end
        end else begin
            r  <= r + { 4'd0, step } + { 5'd0, step!=0 && !carin };
            b1 <= b1 << 1;
            b2 <= b2 << 1;
        end
    end
end


`ifdef SIMULATION
`ifdef POLE_ROADLOG
// every horizontal offset read, with the time (road.log)
integer froad;
initial froad=$fopen("road.log","w");
always @(posedge clk) if( pxl_cen && hdump==RD_HOFS+9'd1 && vdump[7] ) begin
    $fdisplay(froad,"R %0t %0d %03x", $time, vdump, ram_data[9:0]); $fflush(froad);
end
`endif
// the row for the next line must be complete before the buffers swap
always @(posedge clk) if( swap && fon && !flate ) begin
    if( misses<10 ) $display("jtpole_road: ROM data late at V=%0d x=%0d (row %0d loaded %0d of 64 chunks)",
        vdump+8'd1, hpos, frow, fcnt);
end
final $display("jtpole_road: %0d road rows missed in total", misses);
// worst time to load a row, in clocks, against the 3072 of a line
integer fclk=0, fmax=0;
always @(posedge clk) begin
    if( pxl_cen && hdump==FSTART ) fclk <= 0; else fclk <= fclk+1;
    if( fdone && !flate && fcnt==6'h3f && fclk>fmax+32 ) begin
        fmax <= fclk;
        $display("jtpole_road: slowest row %0d, %0d clk (%0d %%)", frow, fclk, fclk*100/3072);
    end
end
`endif

jtframe_linebuf #(.DW(23),.AW(6)) u_buf(
    .clk        ( clk           ),
    .LHBL       ( swap_n        ),
    .wr_addr    ( buf_waddr     ),
    .wr_data    ( buf_din       ),
    .we         ( buf_we        ),
    .rd_addr    ( chunk[5:0]    ),
    .rd_data    ( buf_dout      ),
    .rd_gated   (               )
);

endmodule
