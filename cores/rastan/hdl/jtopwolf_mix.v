/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 24-7-2026 */

// Operation Wolf volume controls. The first TC0060DCA sets the levels of the
// two MSM5205 paths. A second TC0060DCA sets the two speaker levels after the
// mix, so it is applied to each channel before jtframe_rcmix adds them.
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
    output signed      [15:0]   fm_lo,
    output signed      [15:0]   fm_ro,
    output signed      [15:0]   va_l,
    output signed      [15:0]   va_r,
    output signed      [15:0]   vb_l,
    output signed      [15:0]   vb_r
);

wire signed [15:0] va_amp, vb_amp;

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

jt060dca u_fm_speakers(
    .rst     ( rst         ),
    .clk     ( clk         ),
    .vol1_we ( spk1_vol_we ),
    .vol2_we ( spk2_vol_we ),
    .din     ( din         ),
    .sin1    ( fm_l        ),
    .sin2    ( fm_r        ),
    .sout1   ( fm_lo       ),
    .sout2   ( fm_ro       )
);

jt060dca u_va_speakers(
    .rst     ( rst         ),
    .clk     ( clk         ),
    .vol1_we ( spk1_vol_we ),
    .vol2_we ( spk2_vol_we ),
    .din     ( din         ),
    .sin1    ( va_amp      ),
    .sin2    ( va_amp      ),
    .sout1   ( va_l        ),
    .sout2   ( va_r        )
);

jt060dca u_vb_speakers(
    .rst     ( rst         ),
    .clk     ( clk         ),
    .vol1_we ( spk1_vol_we ),
    .vol2_we ( spk2_vol_we ),
    .din     ( din         ),
    .sin1    ( vb_amp      ),
    .sin2    ( vb_amp      ),
    .sout1   ( vb_l        ),
    .sout2   ( vb_r        )
);

endmodule
