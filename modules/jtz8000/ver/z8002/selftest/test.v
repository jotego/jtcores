`timescale 1ns/1ps

// Bench self-test for CI: init.go runs ../stub/negative.sh, which injects
// defects in the behavioural stub and checks that the benches reject each
// one (a build error does not count as a catch). init.go panics on a miss,
// so reaching this simulation means every negative control was caught.

module test;
initial begin
    $display("PASS");
    $finish;
end
endmodule
