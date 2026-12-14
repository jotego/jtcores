/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 14-12-2026 */

`timescale 1ns/1ps

module test;

reg clk = 0;
always #5 clk = ~clk;

reg         rst = 1, latch = 0, publish = 0;
reg  [ 4:0] generation = 1;
wire [10:0] live_addr;
reg  [15:0] live_data;
reg  [ 8:0] render_slot = 0;
wire [47:0] render_data;
wire        valid;

jtbackfi_objsnap dut(
    .clk         ( clk         ),
    .rst         ( rst         ),
    .latch       ( latch       ),
    .publish     ( publish     ),
    .live_addr   ( live_addr   ),
    .live_data   ( live_data   ),
    .render_slot ( render_slot ),
    .render_data ( render_data ),
    .valid       ( valid       )
);

always @(posedge clk) live_data <= {generation,live_addr};

`include "test_tasks.vh"

task handoff;
    begin
        publish = 1;
        @(negedge clk);
        publish = 0;
    end
endtask

task check_slot(input [8:0] slot, input [4:0] expected_generation);
    begin
        render_slot = slot;
        @(negedge clk);
        assert_msg(valid===1'b1,"snapshot should be valid");
        assert_msg(render_data==={expected_generation,slot,2'd2,
                                   expected_generation,slot,2'd1,
                                   expected_generation,slot,2'd0},
                   $sformatf("slot %0d contains the wrong snapshot data",slot));
    end
endtask

integer slot;

initial begin
    repeat(3) @(negedge clk);
    rst = 0;
    assert_msg(valid===1'b0,"reset must invalidate both banks");

    latch = 1;
    repeat(30) @(negedge clk);
    handoff();
    assert_msg(valid===1'b0,"handoff exposed a partial copy");
    repeat(1540) @(negedge clk);
    assert_msg(valid===1'b0,"copy published before handoff");
    handoff();
    check_slot(0,1);
    check_slot(511,1);
    latch = 0;

    generation = 2;
    @(negedge clk);
    latch = 1;
    @(negedge clk);
    latch = 0;
    repeat(500) @(negedge clk);
    check_slot(0,1);
    handoff();
    check_slot(511,1);

    generation = 3;
    latch = 1;
    @(negedge clk);
    latch = 0;
    repeat(1540) @(negedge clk);
    check_slot(0,1);
    check_slot(511,1);
    handoff();
    for( slot=0; slot<512; slot=slot+1 ) check_slot(slot[8:0],3);
    pass();
end

endmodule
