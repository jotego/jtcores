/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 6-12-2019 */

///////////////////////////////////////////////////////////////////////////
// Fractional clock enable signal
// W refers to the number of divided down cen signals available
// each one is divided by 2
// generation is halted while busy input is high, and lost
// cycles are recovered once busy goes low

/* verilator tracing_on */

module jtframe_gated_cen #( parameter
    W     =  2,
    MFREQ = `ifdef JTFRAME_MCLK `JTFRAME_MCLK/1000 `else 48000 `endif,
    NUM   = 1,
    DEN   = 8,
    CW    = $clog2(DEN+NUM*2)+4
)(
    input              rst,
    input              clk,
    input              busy,
    output     [W-1:0] cen,

    output     [ 15:0] fave, fworst // average cpu_cen frequency in kHz
);

localparam NUM2   = NUM<<1,
           DIGITS = (MFREQ*NUM)/DEN>9999 ? 5 : 4,
           MAXOUT = {CW{1'b1}};

wire          over;
wire [  CW:0] cencnt_nx, sum, alt, rec_nx;
reg  [CW-1:0] cencnt=0, rec;
reg  [ W-1:0] toggle=0, toggle_l=0, pre=0;
wire [DIGITS*4-1:0] full_ave, full_worst;
wire          glitch, cnt_en;
integer       i;
reg           rst_r=0, rst_l=0;
wire          restart = rst_l & ~rst_r;

// rst_r, not rst, overrides busy: rst often comes from another clock domain
// and a combinational path from it through cen to the consumers fails timing
assign cnt_en    = !busy || rst_r;
assign glitch    = pre[0] & busy & ~rst_r;
assign cen       = pre & {W{(~busy | rst_r) & ~restart}};
assign over      = cencnt > DEN[CW-1:0]-NUM2[CW-1:0];
assign cencnt_nx = {1'b0,cencnt}+NUM2[CW:0] - ((over && cnt_en) ? DEN[CW:0] : {CW+1{1'b0}});
assign rec_nx    = {1'b0,cencnt}+NUM2[CW:0];
assign alt       = {1'b0,rec}+(NUM2[CW:0]<<1);
assign fave      = full_ave[  DIGITS*4-1-:16];
assign fworst    = full_worst[DIGITS*4-1-:16];

function [CW-1:0] clip(input [CW:0]a); begin
    clip = a[CW] ? MAXOUT : a[CW-1:0];
end endfunction

always @(posedge clk) begin
    rst_r  <= rst;
    rst_l  <= rst_r;
    cencnt <= clip(cencnt_nx);
    rec    <= clip(rec_nx);
    if(glitch) begin
        cencnt <= clip(alt);
    end
    if( over && cnt_en ) begin
        toggle <= toggle + 1'd1;
        toggle_l <= toggle;
        pre <= ~toggle & toggle_l;
    end else begin
        pre <= 0;
    end
    if( restart ) begin
        cencnt   <= 0;
        rec      <= 0;
        toggle   <= 0;
        toggle_l <= 0;
        pre      <= 0;
    end
end

`ifdef SIMULATION
reg bad=0, rst2=1, busy2=0;
reg [2:0] badcnt=0;

always @(posedge clk) begin
    if( pre[0] ) rst2<=rst;
    if( !rst2 && busy && cen!=0 ) begin
        $display("%m cen active while busy was high. Is busy dependent on a different clock domain?");
        bad<=1;
    end
    if(bad) begin
        badcnt <= badcnt+1;
        if( &badcnt ) $finish;
    end
    if( rst ) begin
        badcnt <= 0;
        bad    <= 0;
    end
end
`endif

jtframe_freqinfo #(.MFREQ( MFREQ ),.DIGITS(DIGITS)) u_info(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pulse      ( cen[0]    ),
    .fave       ( full_ave  ), // average cpu_cen frequency in kHz
    .fworst     ( full_worst)
);

endmodule