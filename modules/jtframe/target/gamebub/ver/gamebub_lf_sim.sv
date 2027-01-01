// SPDX-License-Identifier: GPL-3.0-or-later
// Game-side line framebuffer only. The LCD and HDMI do not use this bus.
module gamebub_lf_sim (
    input wire clk, rst, pxl_cen, pxl2_cen, hs, vs, LHBL, LVBL,
    input wire [8:0] game_hdump, ln_addr,
    input wire [7:0] game_vrender,
    input wire [15:0] ln_data,
    input wire ln_we, ln_done, fb_keep,
    output wire ln_vs, ln_lvbl, ln_hs,
    output wire [7:0] ln_v,
    output wire [15:0] ln_pxl, ln_dout
);
wire sram_ceN, sram_weN, sram_oeN, sram_dataDir;
wire [1:0] sram_writeMaskN;
wire [17:0] sram_address;
wire [15:0] sram_dataOut, sram_dataIn;

jtframe_gamebub_lf u_lf (.*);

// IS61WV25616BLL-10. Above 100 MHz tAA spans two sample clocks.
// The separate pin test checks sub-cycle setup, hold and bus turnaround.
bit [15:0] mem [0:262143];
bit initialized;
bit drove, read_enabled;
reg [17:0] last_addr;
wire ready = `JTFRAME_MCLK <= 100000000 || last_addr == sram_address;
assign sram_dataIn = !sram_ceN && !sram_oeN && ready ? mem[sram_address] : 16'b0;
always @(posedge clk) begin
    last_addr <= sram_address;
    drove <= !sram_ceN && sram_dataDir;
    read_enabled <= !sram_ceN && !sram_oeN;
    // jtsim toggles the clocks briefly before asserting the first reset.
    if (rst) initialized <= 1;
    if (initialized && !sram_ceN) begin
        if (!sram_oeN && sram_dataDir) $fatal(1, "Game Bub SRAM contention");
        if ((!sram_oeN && drove) || (sram_dataDir && read_enabled))
            $fatal(1, "Game Bub SRAM changed direction without a turnaround clock");
        if (!sram_weN) begin
            if (!sram_dataDir) $fatal(1, "Game Bub SRAM write without data");
            if (!sram_writeMaskN[0]) mem[sram_address][7:0] <= sram_dataOut[7:0];
            if (!sram_writeMaskN[1]) mem[sram_address][15:8] <= sram_dataOut[15:8];
        end
    end
end
endmodule
