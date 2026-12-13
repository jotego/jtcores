/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1, port_sel = 0, wr = 0;
reg  [ 7:0] din = 0, joystick = 8'hff;
reg  [15:0] dips = 16'hffff, joyana_l = 0, joyana_r = 0;
reg  [ 2:0] ctrl_type;
wire [ 7:0] dout;
integer i, j;
reg [2:0] gray [0:7];

always #5 clk = ~clk;

jttopspe_ioc u_ioc(
    .rst       ( rst       ),
    .clk       ( clk       ),
    .port_sel  ( port_sel  ),
    .wr        ( wr        ),
    .din       ( din       ),
    .dout      ( dout      ),
    .dips      ( dips      ),
    .joystick  ( joystick  ),
    .ctrl_type ( ctrl_type ),
    .joyana_l  ( joyana_l  ),
    .joyana_r  ( joyana_r  ),
    .dial_x    ( 2'd0      ),
    .coin      ( 2'b11     ),
    .start     ( 1'b1      ),
    .service   ( 1'b1      ),
    .tilt      ( 1'b1      ),
    .test_n    ( 1'b1      )
);

task check_port(input [7:0] port, input [7:0] expected);
    begin
        @(negedge clk);
        port_sel = 1;
        wr = 1;
        din = port;
        @(negedge clk);
        wr = 0;
        port_sel = 0;
        #1;
        if (dout !== expected)
            $fatal(1, "type %d L=%h R=%h port %h got %h expected %h",
                ctrl_type, joyana_l, joyana_r, port, dout, expected);
    end
endtask

task check_pedals(input [2:0] gas, input [2:0] brake);
    begin
        check_port(8'h03, {gas,   5'h1f});
        check_port(8'h02, {brake, 5'h13});
    end
endtask

task check_steer(input [15:0] expected);
    begin
        check_port(8'h0c, expected[7:0]);
        check_port(8'h0d, expected[15:8]);
    end
endtask

initial begin
    {gray[0],gray[1],gray[2],gray[3],gray[4],gray[5],gray[6],gray[7]} =
        {3'd0,3'd1,3'd3,3'd2,3'd6,3'd7,3'd5,3'd4};
    repeat (3) @(negedge clk);
    rst = 0;
    ctrl_type = 0;
    for (i=0; i<256; i=i+1) begin
        joyana_l = {8'd0, i[7:0]};
        joyana_r = {i[7:0], 8'd0};
        check_steer({{8{i[7]}}, i[7:0]});
        check_pedals(i[7] ? gray[~i[6:4]] : 3'd0, i[7] ? 3'd0 : gray[i[6:4]]);
    end
    for (i=0; i<8; i=i+1) begin
        for (j=0; j<8; j=j+1) begin
            ctrl_type = 1;
            joyana_l = {1'b0, j[2:0], 4'hf, 8'h81};
            joyana_r = {8'h80, 1'b0, i[2:0], 4'hf};
            check_pedals(gray[i], gray[j]);
            check_steer(16'hff81);
            ctrl_type = 2;
            joyana_l = {1'b1, ~i[2:0], 4'd0, 8'h35};
            joyana_r = {1'b1, ~j[2:0], 4'd0, 8'h7f};
            check_pedals(gray[i], gray[j]);
            check_steer(16'h0035);
        end
    end
    ctrl_type = 1;
    joyana_l = 16'h8000;
    joyana_r = 16'h0080;
    check_pedals(0, 0);
    joystick[4] = 0;
    check_pedals(4, 0);
    joystick[5:4] = 2'b01;
    check_pedals(0, 4);
    joystick = 8'hfe;
    check_steer(16'h0060);
    joystick = 8'hfd;
    check_steer(16'hffa0);
    joystick = 8'hff;
    dips[1:0] = 0;
    joyana_l = 16'h207f;
    joyana_r = 16'h0040;
    check_pedals(6, 3);
    dips[1:0] = 2;
    check_steer(16'hff80);
    check_pedals(1, 1);
    joystick[4] = 0;
    check_pedals(0, 1);
    joystick[5:4] = 2'b01;
    check_pedals(1, 0);
    $display("PASS");
    $finish;
end

endmodule
