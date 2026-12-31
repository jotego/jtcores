`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

reg clk=0, sys_rd=0, sys_wr=0;
reg [31:2] sys_addr=0;
reg [31:0] sys_dout=0;
wire [31:0] sys_din;
wire docked, inmenu, rst_req_n;

always #5 clk=~clk;

task command(input [15:0] code, input [31:0] arg);
    begin
        @(negedge clk);
        sys_wr=1;
        sys_addr=32'hf8000020>>2;
        sys_dout=arg;
        @(negedge clk);
        sys_addr=32'hf8000000>>2;
        sys_dout={"CM",code};
        @(negedge clk);
        sys_wr=0;
        @(negedge clk);
        sys_rd=1;
        @(negedge clk);
        sys_rd=0;
        assert_msg(sys_din==={"OK",16'd0},"Host command not acknowledged");
    end
endtask

initial begin
    @(negedge clk);
    assert_msg(docked===0,"Start handheld");
    command(16'h00b2,1);
    command(16'h0011,0);
    assert_msg(docked && rst_req_n,"Dock state at reset exit");
    command(16'h00b0,1);
    command(16'h00b2,32'hfffffffe);
    assert_msg(inmenu && !docked,"Undock in menu");
    command(16'h00b2,1);
    command(16'h00b0,0);
    assert_msg(!inmenu && docked,"Dock in menu");
    @(negedge clk);
    sys_addr=32'hfb000000>>2;
    sys_rd=1;
    @(negedge clk);
    sys_rd=0;
    assert_msg(sys_din===32'h8000,"Read back saved settings");
    command(16'h00b2,0);
    assert_msg(!docked,"Undock while running");
    pass();
end

jtframe_pocket_cmd uut(
    .clk         ( clk          ),
    .rst_req_n   ( rst_req_n    ),
    .sys_addr    ( sys_addr     ),
    .sys_rd      ( sys_rd       ),
    .sys_din     ( sys_din      ),
    .ioctl_din32 ( 32'd0        ),
    .sys_wr      ( sys_wr       ),
    .sys_dout    ( sys_dout     ),
    .dipsw       ( 32'd0        ),
    .status      ( 64'h8000     ),
    .down_index  (              ),
    .ds_done     (              ),
    .docked      ( docked       ),
    .inmenu      ( inmenu       )
);

endmodule
