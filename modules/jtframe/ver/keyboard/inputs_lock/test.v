`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

localparam [31:0] KEY=32'hABCDEF01;

reg         clk=0, rst=1, vs=0, ioctl_lock=0, ioctl_wr=0;
reg  [15:0] joy1=0;
reg  [12:0] ioctl_addr=0;
reg  [ 7:0] ioctl_dout=0;
wire [ 9:0] game_joy1;
wire        locked;
integer     k;

always #5 clk=~clk;

initial begin
    $dumpfile("test.lxt");
    $dumpvars;
    $dumpon;
end

task frame;
begin
    repeat (8) @(negedge clk);
    vs=1;
    repeat (4) @(negedge clk);
    vs=0;
    repeat (4) @(negedge clk);
end
endtask

task load(input [31:0] first, input [31:0] rest);
begin
    ioctl_lock=1;
    for( k=0; k<32; k=k+1 ) begin
        @(negedge clk);
        ioctl_addr = k[12:0];
        ioctl_dout = k<4 ? first[8*k[1:0]+:8] : rest[8*k[1:0]+:8];
        ioctl_wr   = 1;
        @(negedge clk);
        ioctl_wr   = 0;
    end
    ioctl_lock=0;
    repeat (3) @(negedge clk);
end
endtask

initial begin
    repeat (4) @(negedge clk);
    rst=0;
    joy1[4]=1;
    frame;
    assert_msg(locked===1'b1,"locked at power up");
    assert_msg(game_joy1[4]===1'b1,"a locked core ignores the joystick");
    load(~KEY, KEY);
    frame;
    assert_msg(locked===1'b1,"the key only counts in the first four bytes");
    load(KEY, ~KEY);
    frame;
    assert_msg(locked===1'b0,"a 32-byte key file unlocks");
    assert_msg(game_joy1[4]===1'b0,"an unlocked core reads the joystick");
    pass();
end

jtframe_inputs #(.BUTTONS(2)) uut(
    .rst          ( rst       ),
    .clk          ( clk       ),
    .vs           ( vs        ),
    .lvbl         ( 1'b0      ),
    .lever_hold   ( 1'b0      ),
    .gun_single   ( 1'b0      ),
    .cab_active   ( 1'b0      ),
    .cab_inputs   ( 21'd0     ),
    .joy_aux_en   ( 1'b1      ),
    .board_joy1   ( joy1      ),
    .board_joy2   ( 16'd0     ),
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
    .ioctl_lock   ( ioctl_lock ),
    .ioctl_addr   ( ioctl_addr ),
    .ioctl_din    ( 8'd0      ),
    .ioctl_dout   ( ioctl_dout ),
    .ioctl_wr     ( ioctl_wr  ),
    .locked       ( locked    ),
    .game_joy1    ( game_joy1 )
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
