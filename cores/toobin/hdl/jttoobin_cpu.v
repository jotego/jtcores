/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 02-12-2026 */

module jttoobin_cpu(
    input             rst,
    input             clk,
    input             cpu_cen,
    input             run,
    input      [ 2:0] ipln,
    input      [15:0] din,
    input             dtackn,
    output     [23:1] addr,
    output     [15:0] dout,
    output     [ 2:0] fc,
    output     [ 1:0] dsn,
    output            rnw,
    output            asn
);

wire [31:0] kernel_addr;
wire [ 1:0] state, kernel_dsn;
wire        skip_fetch;
wire        fetch = state == 2'b00;
wire        req   = state != 2'b01 && !(fetch && skip_fetch);
wire        iack  = &fc;
reg         active;

wire tick = cpu_cen && (run || active);
wire done = active && (!dtackn || iack);
wire ce   = tick && (!active && !req || done);

assign addr = kernel_addr[23:1];
assign asn  = !active;
assign dsn  = fetch ? 2'b00 : kernel_dsn;

always @(posedge clk) begin
    if (rst) active <= 0;
    else if (tick) active <= !active ? req : !done;
end

jttoobin_68010_kernel u_cpu(
    .clk        ( clk           ),
    .rstn       ( !rst          ),
    .ce         ( ce            ),
    .din        ( din           ),
    .ipln       ( ipln          ),
    .addr       ( kernel_addr   ),
    .dout       ( dout          ),
    .rnw        ( rnw           ),
    .udsn       ( kernel_dsn[1] ),
    .ldsn       ( kernel_dsn[0] ),
    .bus_state  ( state         ),
    .fc         ( fc            ),
    .skip_fetch ( skip_fetch    )
);

endmodule
