/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 10-12-2026 */

module jtwizdfi_palette(
    input             rst, clk,
    input      [11:0] cpu_addr,
    input      [15:0] cpu_din,
    input      [ 1:0] cpu_we,
    output     [15:0] cpu_dout,
    input             start,
    output            busy,
    input      [10:0] pal_addr,
    output     [23:0] pal_data
);

reg        running, read_valid, start_l;
reg [10:0] scan, written;
wire [15:0] xb, gr, cpu_xb, cpu_gr;

assign busy = running || read_valid;
assign cpu_dout = cpu_addr[0] ? cpu_gr : cpu_xb;

always @(posedge clk) begin
    if (rst) begin
        scan       <= 0;
        written    <= 0;
        start_l    <= 0;
        running    <= 0;
        read_valid <= 0;
    end else begin
        start_l    <= start;
        written    <= scan;
        read_valid <= running;
        if (start && !start_l && !busy) begin
            scan    <= 0;
            running <= 1;
        end else if (running) begin
            scan    <= scan + 1'd1;
            running <= !(&scan);
        end
    end
end

jtframe_dual_ram16 #(
    .AW ( 11 )
) u_xb(
    .clk0  ( clk                                 ),
    .addr0 ( cpu_addr[11:1]                      ),
    .data0 ( cpu_din                             ),
    .we0   ( cpu_we & {2{!busy && !cpu_addr[0]}} ),
    .q0    ( cpu_xb                              ),
    .clk1  ( clk                                 ),
    .addr1 ( scan                                ),
    .data1 ( 16'd0                               ),
    .we1   ( 2'b00                               ),
    .q1    ( xb                                  )
);

jtframe_dual_ram16 #(
    .AW ( 11 )
) u_gr(
    .clk0  ( clk                                ),
    .addr0 ( cpu_addr[11:1]                     ),
    .data0 ( cpu_din                            ),
    .we0   ( cpu_we & {2{!busy && cpu_addr[0]}} ),
    .q0    ( cpu_gr                             ),
    .clk1  ( clk                                ),
    .addr1 ( scan                               ),
    .data1 ( 16'd0                              ),
    .we1   ( 2'b00                              ),
    .q1    ( gr                                 )
);

jtframe_dual_ram #(
    .AW ( 11 ),
    .DW ( 24 )
) u_active(
    .clk0  ( clk                        ),
    .addr0 ( written                    ),
    .data0 ( {gr[7:0],gr[15:8],xb[7:0]} ),
    .we0   ( read_valid                 ),
    .q0    (                            ),
    .clk1  ( clk                        ),
    .addr1 ( pal_addr                   ),
    .data1 ( 24'd0                      ),
    .we1   ( 1'b0                       ),
    .q1    ( pal_data                   )
);

endmodule
