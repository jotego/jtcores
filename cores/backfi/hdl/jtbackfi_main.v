/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jtbackfi_main(
    input             rst, clk, cen, run, vblank, clr_irq,
    input             delay_read, device_ready,
    input      [31:0] board_data,
    output     [31:0] addr, data,
    output     [ 3:0] sel,
    output            access, write, ack,
    output     [17:0] rom_addr,
    output            rom_cs,
    input      [31:0] rom_data,
    input             rom_ok,
    input      [24:0] rom_pre_addr,
    output     [24:0] rom_post_addr
);

wire        is_rom = addr[31:20] == 0;
wire [31:0] decoded_rom;
wire [17:0] scrambled_addr;
wire [31:0] raw_rom = {rom_data[23:16], rom_data[31:24], rom_data[7:0], rom_data[15:8]};

assign rom_addr      = addr[19:2];
assign rom_cs        = access && !write && is_rom;
assign rom_post_addr = {6'd0, scrambled_addr, rom_pre_addr[0]};
jtosman_deco156 u_rom_data(
    .a        ( rom_addr    ),
    .dec_addr (             ),
    .raw      ( raw_rom     ),
    .dec      ( decoded_rom )
);

jtosman_deco156 u_rom_addr(
    .a        ( rom_pre_addr[18:1] ),
    .dec_addr ( scrambled_addr     ),
    .raw      ( 32'd0              ),
    .dec      (                    )
);

`ifdef NOMAIN
assign addr   = 0;
assign data   = 0;
assign sel    = 0;
assign access = 0;
assign write  = 0;
assign ack    = 0;
`else
wire cyc, stb, irq;
reg  read_ready;

assign access = cyc && stb;
assign ack = access && (!rom_cs || rom_ok) && (!delay_read || write || read_ready) && device_ready;

always @(posedge clk) begin
    if (rst) read_ready <= 0;
    else     read_ready <= access && delay_read && !write && !ack;
end

jtframe_edge u_irq(
    .rst    ( rst     ),
    .clk    ( clk     ),
    .edgeof ( vblank  ),
    .clr    ( clr_irq ),
    .q      ( irq     )
);

a23_core u_arm(
    .i_clk        ( clk                               ),
    .i_reset      ( rst                               ),
    .i_irq        ( irq                               ),
    .i_firq       ( 1'b0                              ),
    .i_system_rdy ( run && cen                        ),
    .o_wb_adr     ( addr                              ),
    .o_wb_sel     ( sel                               ),
    .o_wb_we      ( write                             ),
    .i_wb_dat     ( is_rom ? decoded_rom : board_data ),
    .o_wb_dat     ( data                              ),
    .o_wb_cyc     ( cyc                               ),
    .o_wb_stb     ( stb                               ),
    .i_wb_ack     ( ack                               ),
    .i_wb_err     ( 1'b0                              ),
    .o_wb_tga     (                                   )
);
`endif

endmodule
