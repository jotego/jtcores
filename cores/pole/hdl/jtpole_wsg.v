/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// WSG digital part (sheets 6B, 7A, 7B). See doc/sound.md

module jtpole_wsg(
    input             rst,
    input             clk,
    input             pxl_cen,      // 6.144 MHz
    input      [ 8:0] hdump,
    input             clson,        // low clears the output latches
    // sound RAM scan port
    output     [ 9:0] scan_addr,
    output reg [ 7:0] scan_dout,
    output reg        scan_we,
    input      [ 7:0] scan_din,
    // wave PROM 11D
    output     [ 7:0] wave_addr,
    input      [ 3:0] wave_data,
    // voice outputs
    output reg [ 3:0] gain1, gain2, gain3, gain4,
    output reg [ 3:0] sel,          // 4051 11F select: bit 3 = CHANL, bits 1-0 = which
    output reg [ 3:0] wave,         // 11E: wave sample
    output reg        slot          // one clk strobe after SBCLK2
);

reg  [ 7:0] fb;             // 10H
reg  [ 3:0] h11;            // 11H upper nibble of 10H
reg         s7;             // 11H SUM7
reg  [ 4:0] idx;            // 10D wave index
reg         cy;             // 10D carry
reg  [ 2:0] ph;             // clk phase inside a pixel
wire [ 8:0] sum;
wire [ 1:0] reg_sel;
wire        act, sbclr, sbclk1, sbclk2;

assign scan_addr = { 4'b1111, hdump[0], hdump[6:4], hdump[3:2] };
assign reg_sel   = hdump[3:2];
assign sum       = { 1'b0, scan_din } + { 1'b0, fb } + { 8'd0, cy };
assign wave_addr = { scan_din[2:0], idx };
// act: middle of the pixel, the RAM has had several clk cycles to answer
assign act    = ph == 3'd4;
assign sbclr  = act && hdump[1:0]==2'b10 && reg_sel==2'd0;
assign sbclk1 = act && hdump[1:0]==2'b11 && reg_sel!=2'd3;
assign sbclk2 = act && hdump[1:0]==2'b11 && reg_sel==2'd3;

always @(posedge clk) begin
    ph <= pxl_cen ? 3'd0 : ph + 3'd1;
end

always @(posedge clk) begin
    if( rst ) begin
        fb        <= 0;
        h11       <= 0;
        s7        <= 0;
        idx       <= 0;
        cy        <= 0;
        scan_we   <= 0;
        scan_dout <= 0;
    end else begin
        scan_we <= 0;
        if( act && !hdump[0] ) fb <= scan_din;     // 1H rising edge
        if( sbclr ) begin
            cy  <= 0;
            idx <= 0;
        end
        if( sbclk1 ) begin
            scan_dout <= sum[7:0];
            scan_we   <= 1;
            cy        <= sum[8];
            idx       <= { sum[3:0], s7 };
            s7        <= sum[7];
            h11       <= fb[7:4];
        end
    end
end

always @(posedge clk) begin
    if( rst || !clson ) begin
        gain1 <= 0;
        gain2 <= 0;
        gain3 <= 0;
        gain4 <= 0;
        sel   <= 0;
        wave  <= 0;
    end else if( sbclk2 ) begin
        gain1 <= scan_din[7:4];
        gain2 <= h11;
        gain3 <= fb[7:4];
        gain4 <= fb[3:0];
        sel   <= scan_din[3:0];
        wave  <= wave_data;
    end
end

always @(posedge clk) slot <= sbclk2;

endmodule
