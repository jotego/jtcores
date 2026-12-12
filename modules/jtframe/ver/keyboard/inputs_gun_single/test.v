`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

reg         clk=0, rst=1;
reg  [15:0] joy1=0, joy2=0, ana1=16'hC040, ana2=16'h40C0;
wire [ 9:0] s_joy1, s_joy2, m_joy1;
wire [ 3:0] s_start, m_start;
wire [ 8:0] s_gun1_x, s_gun1_y, s_gun2_x, s_gun2_y,
            s_cross1_x, s_cross1_y, s_cross2_x, s_cross2_y,
            m_gun1_x, m_gun1_y;
wire [ 1:0] s_cross_disable;

localparam [8:0] P1_X=288, P1_Y=56, P2_X=96, P2_Y=168;

always #5 clk=~clk;

task wait_clk;
    repeat (16) @(negedge clk);
endtask

initial begin
    repeat (4) @(negedge clk);
    rst=0;
    wait_clk;
    assert_msg(s_gun1_x==P1_X && s_gun1_y==P1_Y,"1P gun starts on the 1P controller");
    assert_msg(s_gun2_x==P2_X && s_gun2_y==P2_Y,"2P gun output keeps the 2P controller");
    assert_msg(s_cross1_x==P1_X && s_cross1_y==P1_Y,"crosshair starts on the 1P controller");
    assert_msg(s_cross_disable[1]===1'b1,"2P crosshair hidden in single-gun mode");
    assert_msg(s_joy1[5:4]===2'b11 && s_start[0]===1'b1,"no buttons at start");

    joy2[4]=1;
    wait_clk;
    assert_msg(s_joy1[4]===1'b0,"2P trigger reaches the 1P input");
    assert_msg(s_gun1_x==P2_X && s_gun1_y==P2_Y,"2P trigger moves the 1P gun to the 2P controller");
    assert_msg(s_cross1_x==P2_X && s_cross1_y==P2_Y,"crosshair follows the 2P controller");
    assert_msg(m_joy1[4]===1'b1,"no merge without gun_single");
    assert_msg(m_gun1_x==P1_X && m_gun1_y==P1_Y,"1P gun unchanged without gun_single");
    joy2[4]=0;
    wait_clk;
    assert_msg(s_joy1[4]===1'b1,"2P trigger release reaches the 1P input");
    assert_msg(s_gun1_x==P2_X && s_gun1_y==P2_Y,"1P gun stays on the 2P controller after release");

    joy2[5]=1;
    wait_clk;
    assert_msg(s_joy1[5]===1'b0,"2P second button reaches the 1P input");
    joy2[5]=0;
    joy2[6]=1;
    wait_clk;
    assert_msg(s_start[0]===1'b0,"2P start reaches the 1P start");
    assert_msg(m_start[0]===1'b1,"2P start stays apart without gun_single");
    joy2[6]=0;
    wait_clk;

    ana2=16'h2010;
    wait_clk;
    assert_msg(s_gun1_x==s_gun2_x && s_gun1_y==s_gun2_y,"1P gun tracks the 2P controller");

    joy1[4]=1;
    wait_clk;
    assert_msg(s_joy1[4]===1'b0,"1P trigger still works");
    assert_msg(s_gun1_x==P1_X && s_gun1_y==P1_Y,"1P trigger takes the gun back");
    joy1[4]=0;
    wait_clk;
    joy1[5]=1;
    joy2[5]=1;
    wait_clk;
    assert_msg(s_gun1_x==P1_X && s_gun1_y==P1_Y,"simultaneous presses keep the current owner");
    joy1[5]=0;
    joy2[5]=0;
    wait_clk;

    joy1[5]=1;
    wait_clk;
    joy2[4]=1;
    wait_clk;
    assert_msg(s_gun1_x==s_gun2_x && s_gun1_y==s_gun2_y,"held 1P button does not block a new 2P press");
    joy1[5]=0;
    joy2[4]=0;
    wait_clk;
    joy1[7]=1;
    joy2[7]=1;
    wait_clk;
    assert_msg(s_gun1_x==s_gun2_x && s_gun1_y==s_gun2_y,"1P coin does not take the gun");
    joy1[7]=0;
    wait_clk;
    assert_msg(s_joy1[7]===1'b1,"2P coin is not merged into the 1P joystick");
    joy2[7]=0;
    wait_clk;

    joy2[4]=1;
    wait_clk;
    joy2[4]=0;
    rst=1;
    wait_clk;
    rst=0;
    wait_clk;
    assert_msg(s_gun1_x==P1_X && s_gun1_y==P1_Y,"reset returns the gun to the 1P controller");
    pass();
end

jtframe_inputs #(.BUTTONS(2)) uut(
    .rst(rst), .clk(clk), .vs(1'b0), .lever_hold(1'b0), .gun_single(1'b1),
    .cab_active(1'b0), .cab_inputs(21'b0), .ioctl_lock(1'b0), .osd_pause(1'b0),
    .key_joy1(10'd0), .key_joy2(10'd0), .key_joy3(10'd0), .key_joy4(10'd0),
    .key_start(4'd0), .key_coin(4'd0), .board_start(4'd0), .board_coin(4'd0),
    .board_joy3(16'd0), .board_joy4(16'd0), .bd_mouse_st(1'b0), .bd_mouse_idx(1'b0),
    .bd_mouse_dx(9'd0), .bd_mouse_dy(9'd0), .bd_mouse_f(8'd0),
    .board_joy1(joy1), .board_joy2(joy2), .ana1(ana1), .ana2(ana2), .gun_crossh_en(1'b1),
    .game_joy1(s_joy1), .game_joy2(s_joy2), .game_start(s_start),
    .gun_1p_x(s_gun1_x), .gun_1p_y(s_gun1_y), .gun_2p_x(s_gun2_x), .gun_2p_y(s_gun2_y),
    .cross1_x(s_cross1_x), .cross1_y(s_cross1_y), .cross2_x(s_cross2_x), .cross2_y(s_cross2_y),
    .cross_disable(s_cross_disable)
);

jtframe_inputs #(.BUTTONS(2)) uut_off(
    .rst(rst), .clk(clk), .vs(1'b0), .lever_hold(1'b0), .gun_single(1'b0),
    .cab_active(1'b0), .cab_inputs(21'b0), .ioctl_lock(1'b0), .osd_pause(1'b0),
    .key_joy1(10'd0), .key_joy2(10'd0), .key_joy3(10'd0), .key_joy4(10'd0),
    .key_start(4'd0), .key_coin(4'd0), .board_start(4'd0), .board_coin(4'd0),
    .board_joy3(16'd0), .board_joy4(16'd0), .bd_mouse_st(1'b0), .bd_mouse_idx(1'b0),
    .bd_mouse_dx(9'd0), .bd_mouse_dy(9'd0), .bd_mouse_f(8'd0),
    .board_joy1(joy1), .board_joy2(joy2), .ana1(ana1), .ana2(ana2), .gun_crossh_en(1'b1),
    .game_joy1(m_joy1), .game_start(m_start), .gun_1p_x(m_gun1_x), .gun_1p_y(m_gun1_y)
);

endmodule
`ifndef VERILATOR
module jtframe_dial(input rst, clk, lhbl, lvbl, mouse_st,
    input [8:0] mouse_dx, mouse_dy, input [9:0] joystick1, joystick2,
    input [8:0] spinner_1, spinner_2, input [1:0] sensty,
    input [7:0] ana_x1, ana_x2,
    input raw, reverse, output [1:0] dial_x, dial_y);
assign dial_x=0;
assign dial_y=0;
endmodule
`endif
