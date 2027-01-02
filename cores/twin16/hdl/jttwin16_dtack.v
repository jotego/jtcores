/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2024 */

module jttwin16_dtack(
    input             clk,
    input             oram_cs,
    output            oeff_cs,
    input             vram_cs,
    input             ASn,
    input             tim,
    input             ab_sel,
    input             dma_bsy,
    input             pre_dtackn,
    input      [15:0] ma_dout, mb_dout, mo_dout,
    output reg [15:0] vdout,
    output            DTACKn
);

reg  vo_dtackn, rd, dout_okn, tim_l;
wire vcs, vacc;

assign oeff_cs = ~dma_bsy & oram_cs;
assign vcs     = (vram_cs | oram_cs) & ~ASn;
assign vacc    = (vram_cs | oeff_cs) & ~ASn;
assign DTACKn  = vcs ? vo_dtackn : pre_dtackn;

always @(posedge clk) begin
    tim_l     <= tim;
    rd        <= tim & ~tim_l;
    vo_dtackn <= dout_okn;
    if( rd ) begin
        vdout    <= oram_cs ? mo_dout : ab_sel ? ma_dout : mb_dout;
        dout_okn <= 0;
    end
    if( !vacc ) begin
        dout_okn  <= 1;
        vo_dtackn <= 1;
        rd        <= 0;
    end
end

endmodule