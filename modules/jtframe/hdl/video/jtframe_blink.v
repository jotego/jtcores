/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 3-1-2025 */

// blink output toggles every frame as long as en==1
// if en==0, blink=0
// rst sets the phase: without it, the phase at the game start depends on how
// many frames went by since the FPGA was configured, and runs differ
module jtframe_blink(
    input      rst,
    input      clk,
    input      vs,
    input      en,      
    output reg blink=0
);

reg vs_l=0, odd=0;

always @(posedge clk) begin
    vs_l <= vs;
    if( vs & ~vs_l ) odd<=~odd;
    if( rst ) odd<=0;
    blink <= !en || odd;
end

endmodule