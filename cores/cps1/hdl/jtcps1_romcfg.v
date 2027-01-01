/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 26-11-2026 */

// Write strobes for the header ranges sent to other modules
// cfg_data holds the byte, registered with the strobes
module jtcps1_romcfg(
    input            clk,
    input            header,
    input            prog_we,
    input      [7:0] prog_addr,
    input      [7:0] prog_data,
    output reg [7:0] cfg_data,
    output reg       cfg_we,     // CPS-B configuration, bytes  8-39
    output           kabuki_we,  // CPS1.5 Kabuki keys,  bytes 48-58
    output reg       key_we      // CPS2 keys,           bytes 44-63
);

reg [1:0] kabuki_sr; // For 96MHz the write pulse must last two cycles

assign kabuki_we = kabuki_sr[0];

always @(posedge clk) if( prog_we ) cfg_data <= prog_data;

always @(posedge clk) begin
    if( prog_we ) begin
        cfg_we <= header && prog_addr>=8'd8 && prog_addr<8'd40;
        key_we <= header && prog_addr>=8'd44 && prog_addr<8'd64;
        if( header && prog_addr>=8'd48 && prog_addr<8'd59 ) kabuki_sr <= 2'b11;
    end else begin
        cfg_we    <= 0;
        key_we    <= 0;
        kabuki_sr <= kabuki_sr>>1;
    end
end

endmodule
