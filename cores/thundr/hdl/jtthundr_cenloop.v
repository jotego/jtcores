/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 15-3-2025 */

module jtthundr_cenloop(
    input             rst,
    input             clk,
    input      [ 1:0] busy,

    output            cen_main, cen_sub, cen_mcu, mcu_seln,

    output     [15:0] fave, fworst // average cpu_cen frequency in kHz
);

// 49.152 crystal on board
parameter FCLK = `JTFRAME_MCLK/1000,
          FCPU =  1536*4, // 49152/1536/4 = 8
          NUM  = 1,
          DEN  = FCLK/FCPU,
          CW   = $clog2(FCLK/FCPU)+4;

reg     [1:0] clk4=0;
reg           cen_main_r=0, cen_sub_r=0, cen_mcu_r=0, mcu_seln_r=0;
reg     [6:0] mcu_sh=0;
wire          over;
wire [  CW:0] cencnt_nx;
reg  [CW-1:0] cencnt=0;
reg     [1:0] blank=0;
reg           blank_ok=0;
reg           rst_l=0;
wire          restart = rst_l & ~rst;
wire          bsyg = busy==0 || rst;

assign cen_main  = cen_main_r & ~restart;
assign cen_sub   = cen_sub_r  & ~restart;
assign cen_mcu   = cen_mcu_r  & ~restart;
assign mcu_seln  = mcu_seln_r & ~restart;
assign over      = blank_ok && !mcu_seln_r && cencnt > DEN[CW-1:0]-{NUM[CW-2:0],1'b0};
assign cencnt_nx = {1'b0,cencnt}+NUM[CW:0] -
                   (over && bsyg ? DEN[CW:0] : {CW+1{1'b0}});


always @(posedge clk) begin
    rst_l      <= rst;
    mcu_sh     <= {mcu_sh[5:0],cen_mcu_r};
    cen_main_r <= clk4==0 &&  mcu_sh[2];
    cen_sub_r  <= clk4==2 &&  mcu_sh[2];
    mcu_seln_r <= clk4==0 && |mcu_sh[3:1];
    if( restart ) begin
        mcu_sh     <= 0;
        cen_main_r <= 0;
        cen_sub_r  <= 0;
        mcu_seln_r <= 0;
    end
end

always @(posedge clk) begin
    if( !blank_ok ) begin
        blank <= blank + 1'd1 ;
        blank_ok <= blank==3;
    end
    cencnt  <= cencnt_nx[CW] ? {CW{1'b1}} : cencnt_nx[CW-1:0];
    if( over && bsyg ) begin
        blank_ok <= 0;
        clk4  <= clk4+2'd1;
        cen_mcu_r <= 1;
    end else begin
        cen_mcu_r <= 0;
    end
    if( restart ) begin
        blank    <= 0;
        blank_ok <= 0;
        cencnt   <= 0;
        clk4     <= 0;
        cen_mcu_r <= 0;
    end
end

jtframe_freqinfo #(.MFREQ( FCLK )) u_info(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pulse      ( cen_main_r),
    .fave       ( fave      ), // average CPU frequency in kHz
    .fworst     ( fworst    )
);

endmodule