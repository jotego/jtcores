// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise the generated core's clock, raster and line-buffer interface.
`timescale 1ns/1ps
module lf_tb;
localparam WIDTH = `JTFRAME_WIDTH;
localparam GALS = WIDTH == 256, OUTRUN = WIDTH == 320;
localparam TOTAL = GALS ? 384 : OUTRUN ? 400 : 512;
localparam ROWS = OUTRUN ? 262 : 264;
reg clk=0, rst=1;
always #(5.0e8 / `JTFRAME_MCLK) clk=~clk;
integer n=0, row=ROWS-1, frames=-1, x=0;
wire pxl_cen = n == `JTFRAME_HSIZE_DIV-1;
wire pxl2_cen = pxl_cen || n == `JTFRAME_HSIZE_DIV/2-1;
// Start the Gals test row two pixels before active video. The mixer
// prefetches 511 and 0 in blanking, then consumes 1..254.
wire [8:0] game_hdump = GALS ? x-1 : OUTRUN ? x+112 : x;
wire [7:0] game_vrender = OUTRUN && x<17 ? row : row==ROWS-1 ? 0 : row+1;
wire hs = GALS ? x>=305 && x<337 : OUTRUN ? x>=16 && x<46 : x<32;
wire vs = row>=ROWS-14 && row<ROWS-11;
wire LHBL = GALS ? x>=2 && x<258 : OUTRUN ? x>=80 : x>=64 && x<480;
// The vertical blank transition happens before the next row counter update.
wire [8:0] video_row = GALS ? (x<258 ? row : row==ROWS-1 ? 0 : row+1) :
                       OUTRUN ? row : row+(x>=482);
wire LVBL = GALS || OUTRUN ? video_row<224 : video_row>=23 && video_row<247;
always @(posedge clk) if (!rst) begin
    n <= pxl_cen ? 0 : n+1;
    if (pxl_cen) begin
        x <= x==TOTAL-1 ? 0 : x+1;
        if (x==TOTAL-1) begin
            if (row==ROWS-1) begin
                frames <= frames+1;
                row <= 0;
            end else row <= row+1;
        end
    end
end
reg [8:0] ln_addr=0;
reg [15:0] ln_data=0;
reg ln_we=0,ln_done=0,fb_keep=0;
wire ln_vs,ln_lvbl,ln_hs,sram_ceN,sram_oeN,sram_weN,sram_dataDir;
wire [7:0] ln_v;
wire [15:0] ln_pxl,ln_dout,sram_dataOut;
wire [1:0] sram_writeMaskN;
wire [17:0] sram_address;
wire [15:0] sram_dataIn;
// Exercise the separate write data and DQ release limits in sram_lf.xdc.
gamebub_sram_pins #(.OUT_NS(7.25), .DATA_NS(16.0), .OE_NS(5.75), .IN_NS(5.4)) sram(.*);
jtframe_gamebub_lf dut(.*);
integer writes=0, reads=0;
reg sparse=0;
function automatic [15:0] pattern(input [17:0] addr);
    pattern = addr[15:0] ^ {addr[17:16], 14'd0};
endfunction
wire [15:0] expected_write = !sparse ? pattern(sram_address) :
    sram_address[0] ? pattern(sram_address) ^ 16'h4000 : 16'd0;
always @(posedge sram_weN) if(!rst && !sram_ceN) begin
    if(!sram_oeN || !sram_dataDir || |sram_writeMaskN) $fatal(1,"SRAM direction");
    if (sram_dataOut !== expected_write)
        $fatal(1,"SRAM write %h data %h expected %h",sram_address,sram_dataOut,expected_write);
    if (fb_keep && (sram_address[17] || sram_dataOut==0))
        $fatal(1,"Keep mode overwrote a transparent pixel or used page one");
    writes=writes+1;
end

// Seed both pages, then draw only odd columns in keep mode for two frames.
// The same sparse image after leaving keep mode must clear even columns.
always @(posedge vs) begin
    sparse <= GALS && frames>=2;
    fb_keep <= GALS && frames>=2 && frames<4;
end
initial forever begin
    @(posedge ln_hs);
    @(negedge clk);
    for(integer col=0;col<512;col=col+1) begin
        ln_addr=col;
        ln_data=pattern({fb_keep ? 1'b0 : dut.frame,ln_v,col[8:0]}) ^ (sparse ? 16'h4000 : 0);
        ln_we=!sparse || col[0];
        repeat(3) @(negedge clk);
    end
    ln_we=0;
    ln_done=1;
    @(negedge clk);
    ln_done=0;
end

// Compare the value sampled by the mixer, before nonblocking updates.
wire visible = GALS ? x<256 : LHBL;
reg [15:0] expected;
always @(posedge clk) if(pxl_cen && visible && LVBL && (GALS ? frames>=2 : frames==4)) begin
    expected = pattern({fb_keep ? 1'b0 : ~dut.frame, row[7:0], game_hdump});
    if (GALS && frames>=3) begin
        if (game_hdump[0]) expected = expected ^ 16'h4000;
        else if (frames>=6) expected = 0;
    end
    if (ln_pxl !== expected)
        $fatal(1,"Frame %d y=%d x=%d saw %h expected %h",frames,row,x,ln_pxl,expected);
    reads=reads+1;
end
initial begin
    repeat(20) @(negedge clk); rst=0;
    wait(frames==(GALS ? 7 : 5));
    if (reads!=WIDTH*224*(GALS ? 5 : 1)) $fatal(1,"Incomplete frame: %d reads",reads);
    $display("PASS Game Bub SRAM %d writes, %d active pixels",writes,reads);
    $finish;
end
initial #150000000 $fatal(1,"timeout");
endmodule
