/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 24-12-2026 */

module jtargus_flip(
    input      rst, clk, flip_cs,
    input      d7,
    output reg flip
);

reg cs_l, d7_l;

always @(posedge clk) begin
    cs_l <= !rst && flip_cs;
    d7_l <= d7;
    if (rst) flip <= 0;
    else if (cs_l && !flip_cs) flip <= d7_l;
end

endmodule
