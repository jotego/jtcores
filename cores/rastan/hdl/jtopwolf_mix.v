/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 24-7-2026 */

// Operation Wolf volume controls. TC0060DCA #1 scales the two MSM5205 paths;
// TC0060DCA #2 applies shared speaker gains to mono YM2151 MIXOUT and both
// PCM paths before jtframe_rcmix sums them.
module jtopwolf_mix(
    input                       rst,
    input                       clk,
    input                       va_vol_we,
    input                       vb_vol_we,
    input                       spk1_vol_we,
    input                       spk2_vol_we,
    input              [ 7:0]   din,
    input signed       [15:0]   fm_l,
    input signed       [15:0]   fm_r,
    input signed       [15:0]   va,
    input signed       [15:0]   vb,
    output reg signed  [15:0]   fm_lo,
    output reg signed  [15:0]   fm_ro,
    output reg signed  [15:0]   va_l,
    output reg signed  [15:0]   va_r,
    output reg signed  [15:0]   vb_l,
    output reg signed  [15:0]   vb_r
);

wire signed [15:0] va_amp, vb_amp;
wire signed [16:0] fm_sum;
wire signed [15:0] fm_mono;
reg  signed [15:0] fm_mono_r;

wire        [15:0] spk1_gain, spk2_gain;
reg         [15:0] spk1_gain_r, spk2_gain_r;
wire signed [16:0] spk1_s, spk2_s;
reg         [ 7:0] spk1_vol, spk2_vol;
reg                spk1_vol_we_l, spk2_vol_we_l;

wire signed [32:0] fm_s1, fm_s2, va_s1, va_s2, vb_s1, vb_s2;

assign fm_sum  = $signed({fm_l[15], fm_l}) + $signed({fm_r[15], fm_r});
assign fm_mono = fm_sum[16:15] == 2'b01 ? 16'sh7fff :
                 fm_sum[16:15] == 2'b10 ? 16'sh8000 :
                                          fm_sum[15:0];

assign spk1_s  = $signed({1'b0, spk1_gain_r});
assign spk2_s  = $signed({1'b0, spk2_gain_r});

assign fm_s1   = fm_mono_r * spk1_s;
assign fm_s2   = fm_mono_r * spk2_s;
assign va_s1   = va_amp    * spk1_s;
assign va_s2   = va_amp    * spk2_s;
assign vb_s1   = vb_amp    * spk1_s;
assign vb_s2   = vb_amp    * spk2_s;

// Reset-free pipeline stage breaks M10K-to-DSP timing path
always @(posedge clk) begin
    spk1_gain_r <= spk1_gain;
    spk2_gain_r <= spk2_gain;
end

always @(posedge clk) begin
    if( rst ) begin
        spk1_vol      <= 8'hff;
        spk2_vol      <= 8'hff;
        spk1_vol_we_l <= 0;
        spk2_vol_we_l <= 0;
        fm_mono_r     <= 0;
        fm_lo         <= 0;
        fm_ro         <= 0;
        va_l          <= 0;
        va_r          <= 0;
        vb_l          <= 0;
        vb_r          <= 0;
    end else begin
        spk1_vol_we_l <= spk1_vol_we;
        spk2_vol_we_l <= spk2_vol_we;
        if( spk1_vol_we && !spk1_vol_we_l ) spk1_vol <= din;
        if( spk2_vol_we && !spk2_vol_we_l ) spk2_vol <= din;
        fm_mono_r <= fm_mono;
        fm_lo     <= fm_s1[31:16];
        fm_ro     <= fm_s2[31:16];
        va_l      <= va_s1[31:16];
        va_r      <= va_s2[31:16];
        vb_l      <= vb_s1[31:16];
        vb_r      <= vb_s2[31:16];
    end
end

jt060dca u_pcm_volume(
    .rst     ( rst       ),
    .clk     ( clk       ),
    .vol1_we ( va_vol_we ),
    .vol2_we ( vb_vol_we ),
    .din     ( din       ),
    .sin1    ( va        ),
    .sin2    ( vb        ),
    .sout1   ( va_amp    ),
    .sout2   ( vb_amp    )
);

jtframe_dual_ram16 #(
    .AW         ( 8                 ),
    .SYNFILE_LO ( "jt060dca_lo.hex" ),
    .SYNFILE_HI ( "jt060dca_hi.hex" )
) u_spk_gain(
    // Port 0: speaker 1 gain
    .clk0  ( clk       ),
    .data0 ( 16'd0     ),
    .addr0 ( spk1_vol  ),
    .we0   ( 2'b00     ),
    .q0    ( spk1_gain ),
    // Port 1: speaker 2 gain
    .clk1  ( clk       ),
    .data1 ( 16'd0     ),
    .addr1 ( spk2_vol  ),
    .we1   ( 2'b00     ),
    .q1    ( spk2_gain )
);

endmodule
