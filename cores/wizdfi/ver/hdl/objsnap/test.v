/* SPDX-FileCopyrightText: 2027 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 01-01-2027 */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1, start = 0, publish = 0;
reg  [ 5:0] generation = 1;
reg  [ 7:0] video_slot = 0;
reg  [15:0] ram_data;
wire [ 9:0] ram_addr;
wire [47:0] video_data;
wire        busy;

always #5 clk = ~clk;
always @(posedge clk) ram_data <= {generation, ram_addr};

jtwizdfi_objsnap dut(
    .rst        ( rst        ),
    .clk        ( clk        ),
    .start      ( start      ),
    .publish    ( publish    ),
    .busy       ( busy       ),
    .ram_addr   ( ram_addr   ),
    .ram_data   ( ram_data   ),
    .video_slot ( video_slot ),
    .video_data ( video_data )
);

`include "test_tasks.vh"

task swap;
    begin
        publish = 1;
        @(negedge clk);
        publish = 0;
    end
endtask

task check_list(input [5:0] expected);
    integer i;
    begin
        for( i=0; i<256; i=i+1 ) begin
            video_slot = i[7:0];
            @(negedge clk);
            assert_msg(video_data==={expected,video_slot,2'd2,
                                    expected,video_slot,2'd1,
                                    expected,video_slot,2'd0},
                       $sformatf("wrong generation or words at slot %0d",i));
        end
    end
endtask

integer n;
initial begin
    repeat(3) @(negedge clk);
    rst = 0;
    start = 1;
    @(negedge clk);
    for( n=0; n<768; n=n+1 ) begin
        assert_msg(busy===1'b1,"early release of sprite RAM");
        assert_msg(ram_addr===(n/3)*4+n%3,"unexpected copy address");
        assert_msg(video_data===48'h0000_0000_0180,"partial first list");
        @(negedge clk);
    end
    assert_msg(busy===1'b1,"missing last read response");
    @(negedge clk);
    assert_msg(busy===1'b0,"held request retriggered copy");
    start = 0;
    swap();
    check_list(1);

    generation = 2;
    start = 1;
    @(negedge clk);
    start = 0;
    check_list(1);
    swap();
    check_list(1);
    repeat(260) @(negedge clk);
    check_list(1);
    swap();
    check_list(2);
    swap();
    check_list(2);

    generation = 3;
    start = 1;
    @(negedge clk);
    start = 0;
    repeat(100) @(negedge clk);
    start = 1;
    generation = 4;
    @(negedge clk);
    start = 0;
    repeat(770) @(negedge clk);
    check_list(2);
    swap();
    check_list(4);
    rst = 1;
    @(negedge clk);
    assert_msg(video_data===48'h0000_0000_0180 && !busy,"stale sprites on reset");
    pass();
end

endmodule
