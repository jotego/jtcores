/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 26-11-2026 */

// EEPROM used by Pang! 3 and by CPS1.5/CPS2 games
// Its contents are the NVRAM dumped/loaded through ioctl
module jtcps1_eeprom(
`ifdef CPS1_SAVESTATE
    input            ss_req, ss_wr, ss_hold, ss_regs_wr,
    input      [6:0] ss_addr,
    input     [15:0] ss_din,
    output    [15:0] ss_dout, ss_regs_dout,
`endif
    input            rst,
    input            clk,
    // chip interface
    input            sclk,
    input            sdi,
    output           sdo,
    input            scs,
    // NVRAM dump/load
    input      [7:0] ioctl_addr,
    input      [7:0] ioctl_dout,
    output     [7:0] ioctl_din,
    input            ioctl_wr,
    input            ioctl_ram
);

`ifdef CPS15
localparam AW=7, DW=8;
`else
localparam AW=6, DW=16;
`endif

wire dump_we;

assign dump_we = ioctl_wr & ioctl_ram;

`ifdef CPS1_SAVESTATE
wire [DW-1:0] ss_raw;
assign ss_dout = {{(16-DW){1'b0}}, ss_raw};
`endif
jt9346_16b8b #(.DW(DW),.AW(AW)) u_eeprom(
`ifdef CPS1_SAVESTATE
    .ss_req      ( ss_req       ),
    .ss_wr       ( ss_wr        ),
    .ss_hold     ( ss_hold      ),
    .ss_regs_wr  ( ss_regs_wr   ),
    .ss_addr     ( ss_addr[AW-1:0] ),
    .ss_din      ( ss_din       ),
    .ss_dout     ( ss_raw       ),
    .ss_regs_dout( ss_regs_dout ),
`endif
    .rst        ( rst       ),
    .clk        ( clk       ),
    // chip interface
    .sclk       ( sclk      ),
    .sdi        ( sdi       ),
    .sdo        ( sdo       ),
    .scs        ( scs       ),
    // Dump access
    .dump_clk   ( clk       ),
    .dump_addr  ( ioctl_addr[(DW==16?AW+1:AW):0] ),
    .dump_we    ( dump_we   ),
    .dump_din   ( ioctl_dout),
    .dump_dout  ( ioctl_din ),
    .dump_flag  (           ),
    .dump_clr   ( ioctl_ram )
);

endmodule
