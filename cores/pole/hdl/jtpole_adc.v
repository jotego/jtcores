/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// ADC0804 8J (sheet 8A). See doc/cpu.md

module jtpole_adc(
    input             rst,
    input             clk,
    input             cen,      // ADC clock (8H)
    input             we,       // conversion start, one-clk strobe
    input             rd,       // result read, one-clk strobe
    input      [ 7:0] vin,
    output reg [ 7:0] dout,
    output reg        intr_n
);

localparam [6:0] CONV_CYCLES = 7'd74;

reg  [6:0] cnt;
reg        busy;

always @(posedge clk) begin
    if( rst ) begin
        cnt    <= 0;
        busy   <= 0;
        dout   <= 0;
        intr_n <= 1;
    end else begin
        if( rd ) intr_n <= 1;
        if( we ) begin
            intr_n <= 1;
            busy   <= 1;
            cnt    <= CONV_CYCLES;
        end else if( busy && cen ) begin
            cnt <= cnt - 7'd1;
            if( cnt==1 ) begin
                busy   <= 0;
                dout   <= vin;
                intr_n <= 0;
            end
        end
    end
end

endmodule
