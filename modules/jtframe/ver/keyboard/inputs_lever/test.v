`timescale 1ns/1ps

// jtframe_inputs with JTFRAME_LEVER=3: button 3 (joystick bit 6) reaches the
// game as the lever level, while the dial emulation still sees the button

module test;

`include "test_tasks.vh"

reg         clk=0, rst=1, vs=0, hold=0;
reg  [15:0] joy1=0, joy2=0;
wire [ 9:0] game_joy1, game_joy2;

always #5 clk=~clk;

task frame;
begin
    repeat (8) @(negedge clk);
    vs=1;
    repeat (4) @(negedge clk);
    vs=0;
    repeat (4) @(negedge clk);
end
endtask

initial begin
    repeat (4) @(negedge clk);
    rst=0;
    frame;
    assert_msg(game_joy1[6]===1'b1 && game_joy2[6]===1'b1,"lever at rest after reset");
    joy1[6]=1;
    joy1[4]=1;
    frame;
    assert_msg(game_joy1[6]===1'b0,"1P press flips the lever");
    assert_msg(game_joy2[6]===1'b1,"2P lever is independent");
    assert_msg(game_joy1[4]===1'b0,"other buttons pass through");
    assert_msg(uut.u_dial.joystick1[6]===1'b0,"dial sees the pressed button");
    joy1[6]=0;
    joy1[4]=0;
    frame;
    assert_msg(game_joy1[6]===1'b0 && game_joy1[4]===1'b1,"release keeps the lever position");
    assert_msg(uut.u_dial.joystick1[6]===1'b1,"dial sees the released button");
    joy1[6]=1;
    frame;
    joy1[6]=0;
    frame;
    assert_msg(game_joy1[6]===1'b1,"second press returns the lever to rest");
    hold=1;
    joy2[6]=1;
    repeat (4) @(negedge clk);
    assert_msg(game_joy2[6]===1'b0,"Hold follows the 2P button");
    joy2[6]=0;
    repeat (4) @(negedge clk);
    assert_msg(game_joy2[6]===1'b1,"Hold follows the 2P button release");
    pass();
end

jtframe_inputs #(.BUTTONS(3)) uut(
    .rst          ( rst       ),
    .clk          ( clk       ),
    .vs           ( vs        ),
    .lvbl         ( 1'b0      ),
    .lever_hold   ( hold      ),
    .gun_single   ( 1'b0      ),
    .cab_active   ( 1'b0      ),
    .cab_inputs   ( 21'd0     ),
    .joy_aux_en   ( 1'b1      ),
    .board_joy1   ( joy1      ),
    .board_joy2   ( joy2      ),
    .board_joy3   ( 16'd0     ),
    .board_joy4   ( 16'd0     ),
    .osd_pause    ( 1'b0      ),
    .key_joy1     ( 10'd0     ),
    .key_joy2     ( 10'd0     ),
    .key_joy3     ( 10'd0     ),
    .key_joy4     ( 10'd0     ),
    .key_start    ( 4'd0      ),
    .key_coin     ( 4'd0      ),
    .board_coin   ( 4'd0      ),
    .board_start  ( 4'd0      ),
    .bd_mouse_dx  ( 9'd0      ),
    .bd_mouse_dy  ( 9'd0      ),
    .bd_mouse_f   ( 8'd0      ),
    .bd_mouse_st  ( 1'b0      ),
    .bd_mouse_idx ( 1'b0      ),
    .ioctl_lock   ( 1'b0      ),
    .game_joy1    ( game_joy1 ),
    .game_joy2    ( game_joy2 )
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
