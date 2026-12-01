/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 1-12-2026 */

module jtchkpop_mcu(
    input              rst, clk, cen,
    input              rd, wr,
    input      [ 7:0]  cpu_dout,
    output reg [ 7:0]  reply,
    output             ready,
    output reg         pending,
    output     [10:0]  rom_addr,
    input      [ 7:0]  rom_data
);

wire [7:0] pa, pb;
reg  [7:0] host_data;
reg        host_pending, last_ack, last_send;

assign ready = !host_pending;

always @(posedge clk) begin
    if( rst ) begin
        host_data    <= 8'hff;
        reply        <= 8'hff;
        host_pending <= 0;
        pending      <= 0;
        last_ack     <= 1;
        last_send    <= 1;
    end else begin
        last_ack  <= pb[1];
        last_send <= pb[2];
        if( wr ) begin
            host_data    <= cpu_dout;
            host_pending <= 1;
        end
        if( pb[1] && !last_ack ) host_pending <= 0;
        if( rd ) pending <= 0;
        if( !pb[2] && last_send ) begin
            reply   <= pa;
            pending <= 1;
        end
    end
end

jtframe_6805mcu u_mcu(
    .clk      ( clk                           ),
    .rst      ( rst                           ),
    .cen      ( cen                           ),
    .wr       (                               ),
    .addr     (                               ),
    .dout     (                               ),
    .irq      ( host_pending                  ),
    .timer    ( 1'b0                          ),
    .pa_in    ( pb[1] ? 8'hff : host_data     ),
    .pa_out   ( pa                            ),
    .pb_in    ( 8'hff                         ),
    .pb_out   ( pb                            ),
    .pc_in    ( {2'b11,!pending,host_pending} ),
    .pc_out   (                               ),
    .rom_addr ( rom_addr                      ),
    .rom_data ( rom_data                      ),
    .rom_cs   (                               )
);

endmodule
