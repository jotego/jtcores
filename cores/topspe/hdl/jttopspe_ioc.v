/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jttopspe_ioc(
    input             rst,
    input             clk,
    input             port_sel,
    input             wr,
    input      [ 7:0] din,
    output     [ 7:0] dout,
    input      [15:0] dips,
    input      [ 7:0] joystick,
    input      [ 2:0] ctrl_type,
    input      [15:0] joyana_l, joyana_r,
    input      [ 1:0] dial_x,
    input      [ 1:0] coin,
    input             start, service, tilt, test_n
);

reg [ 7:0] port_num, port4;
reg [15:0] dial_count;
reg [ 7:0] port_data;
wire       dial_dir, dial_step;
wire       standard = dips[1:0] == 2'd2;
wire [ 7:0] wheel, brake_adc, accel_adc;
wire [15:0] steer = (standard ? dial_count : {8'd0, wheel}) - 16'd128;
wire [ 2:0] brake = standard ? {2'b00, joystick[5]} : pedal_gray(brake_adc);
wire [ 2:0] accel = standard ? {2'b00, joystick[4]} : pedal_gray(accel_adc);

function [2:0] pedal_gray(input [7:0] value);
    pedal_gray = value[7:5] ^ {1'b0, value[7:6]};
endfunction

jtttnose_controls u_controls(
    .ctrl_type   ( ctrl_type     ),
    .directions  ( joystick[1:0] ),
    .buttons     ( joystick[5:4] ),
    .joyana_l    ( joyana_l      ),
    .joyana_r    ( joyana_r      ),
    .steering    ( wheel         ),
    .accelerator ( accel_adc     ),
    .brake       ( brake_adc     )
);

assign dout = port_sel ? port_num : port_data;

always @* begin
    case (port_num)
        8'h00: port_data = {dips[7:3], dips[2] & test_n, dips[1:0]};
        8'h01: port_data = dips[15:8];
        8'h02: port_data = {brake, service, ~coin[0], ~coin[1], 2'b11};
        8'h03: port_data = {accel, joystick[7], start, 1'b1, tilt, joystick[6]};
        8'h04: port_data = port4;
        8'h07: port_data = 8'd0;
        8'h0c: port_data = steer[7:0];
        8'h0d: port_data = steer[15:8];
        default: port_data = 8'hff;
    endcase
end

always @(posedge clk) begin
    if (rst) begin
        port_num   <= 0;
        port4      <= 0;
        dial_count <= 0;
    end else begin
        if (wr && port_sel)                    port_num <= din;
        if (wr && !port_sel && port_num == 8'h04) port4 <= din;
        if (dial_step) dial_count <= dial_dir ? dial_count + 16'd1 : dial_count - 16'd1;
    end
end

jt4701_axis u_dial(
    .clk       ( clk       ),
    .rst       ( rst       ),
    .sigin     ( dial_x    ),
    .flag_clrn ( 1'b1      ),
    .flagn     (           ),
    .axis      (           ),
    .dir       ( dial_dir  ),
    .step      ( dial_step )
);

endmodule
