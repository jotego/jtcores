`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

reg        clk=0, rst=1, vs=0, hold=0;
reg  [3:0] btn_n=4'hf;
wire [3:0] lever_n;
integer    k;

always #10 clk = ~clk;

// one frame: vs rises once, sampling the buttons
task frame;
begin
    repeat(20) @(negedge clk);
    vs = 1;
    repeat(5) @(negedge clk);
    vs = 0;
end
endtask

task check(input [3:0] want, input string msg);
begin
    @(negedge clk);
    if( lever_n !== want ) begin
        $display("lever_n=%b, expected %b: %s", lever_n, want, msg);
        fail();
    end
end
endtask

initial begin
    $dumpfile("test.lxt");
    $dumpvars;
    $dumpon;
end

initial begin
    // a button held through reset must not flip the lever
    btn_n = 4'b1110;
    repeat(4) frame;
    check(4'hf, "rest during reset");
    rst = 0;
    frame; frame;
    check(4'hf, "held through reset, no flip");
    btn_n = 4'hf;
    frame;
    check(4'hf, "released, still at rest");
    // Toggle: each press flips, per player
    btn_n = 4'b1110;
    check(4'hf, "no flip before the frame sample");
    frame;
    check(4'b1110, "1P press flips");
    frame; frame;
    check(4'b1110, "holding does not flip again");
    btn_n = 4'hf;
    frame;
    check(4'b1110, "release keeps the position");
    btn_n = 4'b1010;
    frame;
    check(4'b1011, "1P flips back, 3P flips");
    btn_n = 4'hf;
    frame;
    // bounces between frame samples are ignored
    for( k=0; k<6; k=k+1 ) begin
        btn_n[1] = ~btn_n[1];
        repeat(2) @(negedge clk);
    end
    btn_n = 4'hf;
    frame;
    check(4'b1011, "bounces between samples ignored");
    btn_n = 4'b1101;
    for( k=0; k<6; k=k+1 ) begin  // bouncy press: flips once
        btn_n[1] = ~btn_n[1];
        repeat(2) @(negedge clk);
    end
    btn_n = 4'b1101;
    frame;
    check(4'b1001, "bouncy press flips once");
    btn_n = 4'hf;
    frame;
    // Hold: the lever follows the button, at once
    hold = 1;
    check(4'hf, "Hold at rest");
    btn_n = 4'b0110;
    check(4'b0110, "Hold follows the buttons");
    btn_n = 4'b1110;
    check(4'b1110, "Hold follows the buttons");
    frame;
    // back to Toggle with a button held: rest, no flip
    hold = 0;
    check(4'hf, "Toggle restarts at rest");
    frame; frame;
    check(4'hf, "held through the mode change, no flip");
    btn_n = 4'hf;
    frame;
    btn_n = 4'b0111;
    frame;
    check(4'b0111, "4P press flips");
    // reset brings the lever back to rest
    btn_n = 4'hf;
    rst = 1;
    check(4'hf, "reset returns to rest");
    rst = 0;
    frame;
    check(4'hf, "rest after reset");
    pass();
end

jtframe_lever uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .vs         ( vs        ),
    .hold       ( hold      ),
    .btn_n      ( btn_n     ),
    .lever_n    ( lever_n   )
);

endmodule
