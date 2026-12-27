/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Step of the current pxl2_cen inside the CPU T-state. See doc/cpu.md

module jtpole_tstate(
    input            rst,
    input            clk,
    input            pxl2_cen,
    input      [8:0] hdump,
    output     [1:0] step,      // step executed by this pxl2_cen
    output           tstart,    // pxl2_cen of step 0
    output           tend       // pxl2_cen of step 3: the T-state ends
);

reg  [1:0] nx;
reg        h0_l;
wire       first;

assign first  = h0_l & hdump[0];
assign step   = first ? 2'd0 : nx;
assign tstart = pxl2_cen && step==0;
assign tend   = pxl2_cen && step==3;

always @(posedge clk) begin
    if( rst ) begin
        h0_l <= 0;
        nx   <= 0;
    end else if( pxl2_cen ) begin
        h0_l <= hdump[0];
        nx   <= step + 2'd1;
    end
end

endmodule
