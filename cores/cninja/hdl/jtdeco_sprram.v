/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 01-12-2026 */

module jtdeco_sprram #(
    parameter AW = 10,
    parameter ENDIAN = 1
)(
    input             rst,
    input             clk,
    input             cen,
    input             buffered,
    input             start,
    output            busy,
    output [AW-1:0]   ram_addr,
    input  [15:0]     ram_data,
    input  [AW-1:0]   video_addr,
    output [15:0]     video_data
);

reg [AW-1:0] addr;
reg running, ready, queued, start_l;
wire request = start && !start_l;
wire we = running && ready && cen;
wire [15:0] shadow_data;

assign busy       = running || queued;
assign ram_addr   = buffered ? addr        : video_addr;
assign video_data = buffered ? shadow_data : ram_data;

always @(posedge clk) begin
    if( rst || !buffered ) begin
        addr    <= 0;
        running <= 0;
        ready   <= 0;
        queued  <= 0;
        start_l <= 0;
    end else begin
        start_l <= start;
        if( !running ) begin
            if( request || queued ) begin
                addr    <= 0;
                running <= 1;
                ready   <= 0;
                queued  <= 0;
            end
        end else begin
            if( request ) queued <= 1;
            ready <= !we;
            if( we ) begin
                addr    <= addr + 1'd1;
                running <= !(&addr);
            end
        end
    end
end

jtframe_dual_ram16 #(
    .AW      ( AW         ),
    .ENDIAN  ( ENDIAN     ),
    .SIMFILE ( "oram.bin" )
) u_snapshot(
    .clk0  ( clk        ),
    .addr0 ( addr       ),
    .data0 ( ram_data   ),
    .we0   ( {2{we}}    ),
    .q0    (            ),
    .clk1  ( clk        ),
    .addr1 ( video_addr ),
    .data1 ( 16'd0      ),
    .we1   ( 2'd0       ),
    .q1    ( shadow_data)
);

endmodule
