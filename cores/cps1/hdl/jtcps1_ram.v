/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 26-11-2026 */

// 68000 RAM bus. Video, object and work RAM share one 1M-word SDRAM space at
// RAM_OFFSET: +0 video RAM, +8_0000 object RAM (CPS2), +C_0000 work RAM.
// The same map is declared in the core's SDRAM configuration.
// With CPS_VRAM, video RAM is held in BRAM instead and the SDRAM video RAM
// reader is not used.
module jtcps1_ram(
    input             rst,      // must not be held during the SDRAM erase
    input             clk,      // graphics/SDRAM clock
    input             clk_cpu,
`ifdef CPS_HISCORE
    input             hs_cs,
    input      [15:1] hs_addr,
`endif
    // 68000
    input             main_ram_cs,
    input             main_vram_cs,
    input             main_oram_cs,
    input      [17:1] main_addr,
    input             main_rnw,
    input      [15:0] main_dout,
    input      [ 1:0] main_dsn,
    output     [15:0] main_data,
    output            main_ok,
    // DMA reads of video RAM
    input             dma_cs,
    input      [17:1] dma_addr,
    output     [15:0] dma_data,
    output            dma_ok,
    // SDRAM: 68000 RAM bus
    output            ram_cs,
    output     [20:1] ram_addr,
    input      [15:0] ram_data,
    input             ram_ok,
    // SDRAM: video RAM reader
    output            vram_cs,
    input      [15:0] vram_data,
    input             vram_ok
);

assign ram_addr =
`ifdef CPS_HISCORE
    hs_cs ? {5'b11000,hs_addr} :
`endif
    { main_ram_cs | main_oram_cs, main_ram_cs, 1'b0, main_addr };

`ifdef CPS_VRAM
wire [15:0] bram_data;
wire        bram_ok;

assign ram_cs    = main_ram_cs | main_oram_cs
`ifdef CPS_HISCORE
    | hs_cs
`endif
    ;
assign vram_cs   = 0;
assign main_data = main_vram_cs ? bram_data : ram_data;
assign main_ok   = main_vram_cs ? bram_ok   : ram_ok;

// The BRAM erase (32768 clk_cpu cycles) must end before the SDRAM erase of
// the RAM bus (1M words) releases the 68000 reset. Its own busy signal
// is not used to hold the CPU
jtcps1_vram u_vram(
    .rst        ( rst           ),
    .clk_cpu    ( clk_cpu       ),
    .clk_gfx    ( clk           ),
    .hold_rst   (               ),
    .cpu_cs     ( main_vram_cs  ),
    .cpu_rnw    ( main_rnw      ),
    .cpu_addr   ( main_addr     ),
    .cpu_din    ( main_dout     ),
    .cpu_dsn    ( main_dsn      ),
    .cpu_dout   ( bram_data     ),
    .cpu_ok     ( bram_ok       ),
    .gfx_cs     ( dma_cs        ),
    .gfx_addr   ( dma_addr      ),
    .gfx_dout   ( dma_data      ),
    .gfx_ok     ( dma_ok        )
);
`else
assign ram_cs    = main_ram_cs | main_vram_cs | main_oram_cs;
assign vram_cs   = dma_cs;
assign main_data = ram_data;
assign main_ok   = ram_ok;
assign dma_data  = vram_data;
assign dma_ok    = vram_ok;
`endif

endmodule
