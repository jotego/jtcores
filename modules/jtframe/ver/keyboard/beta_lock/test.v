`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

localparam [31:0] KEY=32'hABCDEF01;

reg        clk=0, ioctl_lock=0, ioctl_wr=0;
reg  [7:0] ioctl_addr=0, ioctl_dout=0;
wire       locked;
integer    k;

always #5 clk=~clk;

initial begin
    $dumpfile("test.lxt");
    $dumpvars;
    $dumpon;
end

task send(input lock, input wr, input [7:0] addr, input [7:0] data);
begin
    @(negedge clk);
    ioctl_lock = lock;
    ioctl_wr   = wr;
    ioctl_addr = addr;
    ioctl_dout = data;
    @(negedge clk);
    ioctl_wr   = 0;
end
endtask

task load(input [31:0] first, input [31:0] rest, input integer len);
begin
    for( k=0; k<len; k=k+1 )
        send(1'b1, 1'b1, k[7:0], k<4 ? first[8*k[1:0]+:8] : rest[8*k[1:0]+:8]);
    ioctl_lock = 0;
    repeat (3) @(negedge clk);
end
endtask

initial begin
    repeat (4) @(negedge clk);
`ifdef JTFRAME_UNLOCKKEY
    assert_msg(locked===1'b1,"locked at power up");
    load(~KEY, KEY, 32);
    assert_msg(locked===1'b1,"the key only counts in the first four bytes");
    load(KEY, ~KEY, 32);
    assert_msg(locked===1'b0,"a 32-byte file unlocks with its first four bytes");
    send(1'b0, 1'b1, 8'd0, 8'h55);
    send(1'b1, 1'b0, 8'd0, 8'h55);
    repeat (3) @(negedge clk);
    assert_msg(locked===1'b0,"other traffic does not change the key");
    load(KEY^32'h0000_0001, KEY, 32);
    assert_msg(locked===1'b1,"wrong byte 0");
    load(KEY^32'h0000_8000, KEY, 32);
    assert_msg(locked===1'b1,"wrong byte 1");
    load(KEY^32'h0010_0000, KEY, 32);
    assert_msg(locked===1'b1,"wrong byte 2");
    load(KEY^32'h8000_0000, KEY, 32);
    assert_msg(locked===1'b1,"wrong byte 3");
    load(KEY, 32'd0, 4);
    assert_msg(locked===1'b0,"an old 4-byte file unlocks");
`else
    assert_msg(locked===1'b0,"no lock without a key");
    load(~KEY, ~KEY, 32);
    assert_msg(locked===1'b0,"no lock after a download");
`endif
    pass();
end

jtframe_beta_lock uut(
    .clk        ( clk        ),
    .ioctl_lock ( ioctl_lock ),
    .ioctl_addr ( ioctl_addr ),
    .ioctl_dout ( ioctl_dout ),
    .ioctl_wr   ( ioctl_wr   ),
    .locked     ( locked     )
);

endmodule
