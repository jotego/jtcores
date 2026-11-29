/* SPDX-License-Identifier: GPL-3.0-or-later */

module test;

reg clk=0;
always #5 clk = ~clk;

reg rst=1, allow=1;
reg modifier=0, start=0, right=0, left=0, down=0, up=0;
reg [1:0] osd_slot=0;
reg osd_save=0, osd_load=0;
wire [1:0] slot;
wire save, load, slot_changed;
integer saves=0, loads=0, selections=0;

jtframe_mr_ss_ui dut(.*);

always @(posedge clk) begin
    if(save) saves <= saves+1;
    if(load) loads <= loads+1;
    if(slot_changed) selections <= selections+1;
end

task automatic ticks(input integer count);
    repeat(count) @(negedge clk);
endtask

initial begin
    ticks(2);
    rst = 0;
    left = 1;
    ticks(3);
    if(slot!=0 || selections!=0) $fatal(1,"Unmodified directions changed the slot");
    modifier = 1;
    ticks(3);
    if(slot!=3 || selections!=1) $fatal(1,"Left did not wrap to slot 4 exactly once");
    left = 0;
    ticks(1);
    right = 1;
    ticks(3);
    if(slot!=0 || selections!=2) $fatal(1,"Right did not wrap to slot 1 exactly once");
    right = 0;
    osd_slot = 2;
    ticks(2);
    if(slot!=2 || selections!=2) $fatal(1,"OSD selection did not update the active slot");

    down = 1;
    ticks(2);
    if(saves!=0) $fatal(1,"Down saved without Start");
    start = 1;
    ticks(4);
    if(saves!=1 || loads!=0 || slot!=2) $fatal(1,"Save chord did not fire exactly once");
    down = 0;
    up = 1;
    ticks(4);
    if(saves!=1 || loads!=1) $fatal(1,"Load chord did not fire exactly once");

    // A chord pressed during a transaction must not fire when it finishes.
    allow = 0;
    up = 0;
    ticks(2);
    down = 1;
    ticks(2);
    allow = 1;
    ticks(2);
    if(saves!=1) $fatal(1,"Busy save chord was queued");

    modifier = 0;
    start = 0;
    down = 0;
    osd_save = 1;
    ticks(1);
    osd_save = 0;
    osd_load = 1;
    ticks(1);
    if(saves!=2 || loads!=2 || slot!=2) $fatal(1,"OSD commands were not passed through");

    $display("PASS");
    $finish;
end

endmodule
