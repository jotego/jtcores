/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 02-12-2026 */

module jttoobin_priority(
    input        cram_n,
    input  [1:0] mo_priority,
    input        mo_transparent,
    input        mo_pixel3,
    input  [1:0] alpha_pixel,
    input        pf_pixel3,
    input  [1:0] pf_priority,
    output [1:0] source_sel
);

wire alpha_opaque = |alpha_pixel;
wire pf_high = pf_priority[pf_pixel3];
wire mo_high = mo_priority[mo_pixel3];

// 7E fuse map and physical pin mapping are in doc/priority-pal.md.
assign source_sel[0] = !(cram_n && (alpha_opaque || mo_transparent || (pf_high && !mo_high)));
assign source_sel[1] = !(cram_n && !alpha_opaque);

endmodule
