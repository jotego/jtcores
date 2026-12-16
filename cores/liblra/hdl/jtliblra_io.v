/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_io(
    input             rst, clk, run,
    input      [ 5:0] addr,
    input      [ 2:0] we,
    input      [ 3:0] din,
    output     [ 7:0] dout,
    input      [ 4:0] right1, right2,
    input      [ 3:0] left1, left2,
    input      [ 1:0] start, coin,
    input             service, test_mode, cabinet,
    input      [ 7:0] dsw1, dsw2,
    output            flip
);

function [3:0] stick(input [3:0] joy);
    stick = {joy[1],joy[2],joy[0],joy[3]};
endfunction

wire [3:0] buttons = {start,right2[4],right1[4]};
wire [3:0] coins = {service,1'b1,coin};
wire [3:0] sw = {test_mode,cabinet,2'b11};
wire [3:0] controls, dips, aux;
assign dout = {4'hf, addr[5] ? aux : addr[4] ? dips : controls};

jtliblra_58xx u_controls(
    .rst  ( rst                                                   ),
    .clk  ( clk                                                   ),
    .run  ( run                                                   ),
    .addr ( addr[3:0]                                             ),
    .we   ( we[0]                                                 ),
    .din  ( din                                                   ),
    .dout ( controls                                              ),
    .pins ( {buttons,stick(right2[3:0]),stick(right1[3:0]),coins} )
);

jtliblra_56xx u_dips(
    .rst  ( rst                                       ),
    .clk  ( clk                                       ),
    .run  ( run                                       ),
    .addr ( addr[3:0]                                 ),
    .we   ( we[1]                                     ),
    .din  ( din                                       ),
    .dout ( dips                                      ),
    .pins ( {dsw1[3:0],dsw2[7:4],dsw2[3:0],dsw1[7:4]} ),
    .out0 ( flip                                      )
);

jtliblra_56xx u_aux(
    .rst  ( rst                                 ),
    .clk  ( clk                                 ),
    .run  ( run                                 ),
    .addr ( addr[3:0]                           ),
    .we   ( we[2]                               ),
    .din  ( din                                 ),
    .dout ( aux                                 ),
    .pins ( {sw,stick(left2),stick(left1),4'd0} ),
    .out0 (                                     )
);

endmodule
