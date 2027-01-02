/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 22-12-2024 */

// time sharing signals run at 768 kHz

module jttwin16_share(
    input                rst,
    input                clk,   // 48 MHz
    input         [ 2:0] hdump,
    output reg           tim1=0,// main CPU has access to video
    output reg           tim2=0,// sub CPU does

    input                dma_bsy,

    input         [15:0] m_dout, s_dout,
    output        [15:0] v_din,
    input         [13:1] m_addr, s_addr,
    // shared RAM
    input         [ 1:0] shm_we, shs_we,
    output        [15:0] shm_dout, shs_dout,
    // video RAM multiplexers
    output        [12:1] vram_addr,
    output        [13:1] osha_addr,

    input          [1:0] om_we, os_we,
    output         [1:0] oram_we,

    input          [1:0] vam_we, vas_we,
    output         [1:0] va_we,

    input          [1:0] vbm_we, vbs_we,
    output         [1:0] vb_we
);

`ifdef SIMULATION
reg [13:1] oma_l, osa_l;
always @(posedge |om_we) oma_l <= m_addr;
always @(posedge |os_we) osa_l <= s_addr;
`endif

localparam [1:0] WRITE_NOT_ALLOWED = 2'b0;

wire [1:0] owe_mux;

assign v_din     = tim1 ? m_dout : s_dout;
assign owe_mux   = tim1 ? om_we  : tim2 ? os_we  : WRITE_NOT_ALLOWED;
assign va_we     = tim1 ? vam_we : tim2 ? vas_we : WRITE_NOT_ALLOWED;
assign vb_we     = tim1 ? vbm_we : tim2 ? vbs_we : WRITE_NOT_ALLOWED;
assign osha_addr = tim1 ? m_addr : s_addr;
assign vram_addr = tim1 ? m_addr[12:1] : s_addr[12:1];

assign oram_we   = dma_bsy ? WRITE_NOT_ALLOWED : owe_mux;

always @(posedge clk) begin
    tim1 <= hdump[2:1]==2;
    tim2 <= hdump[2:1]==3;
end
/* verilator tracing_off */
jtframe_dual_ram16 #(.AW(13)) u_shram(
    // Port 0 - main CPU
    .clk0   ( clk       ),
    .data0  ( m_dout    ),
    .addr0  (m_addr[13:1]),
    .we0    ( shm_we    ),
    .q0     ( shm_dout  ),
    // Port 1 - sub CPU
    .clk1   ( clk       ),
    .data1  ( s_dout    ),
    .addr1  (s_addr[13:1]),
    .we1    ( shs_we    ),
    .q1     ( shs_dout  )
);

endmodule
