/* SPDX-FileCopyrightText: 2027 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 1-1-2027 */

module jtframe_gamevol #(parameter HEADER=8)(
    input            clk,
    input            header,
    input      [7:0] ioctl_addr,
    input            ioctl_wr,
    input      [7:0] ioctl_dout,
    input      [7:0] snd_vol,
    output reg [7:0] gain=8'h80
);

localparam VOLUME = HEADER-4;

wire [ 7:0] game_vol;
reg  [15:0] raw=16'h4000;

jtframe_headerbyte #(.OFFSET(VOLUME),.INIT(8'h80)) u_byte(
    .clk        ( clk       ),
    .header     ( header    ),
    .ioctl_addr ( ioctl_addr),
    .ioctl_wr   ( ioctl_wr  ),
    .ioctl_dout ( ioctl_dout),
    .dout       ( game_vol  )
);

always @(posedge clk) begin
    raw  <= snd_vol*game_vol;
    gain <= raw[15] ? 8'hff : raw[14-:8];
end

endmodule
