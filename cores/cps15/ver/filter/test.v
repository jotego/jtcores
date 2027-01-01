module test;

reg clk=0, rst=1, amp=0;
reg signed [15:0] lin=0, rin=0;
wire signed [15:0] lout, rout;
wire signed [15:0] shift_l, shift_r;
integer n;

`include "test_tasks.vh"

always #5 clk=~clk;

always @(negedge clk) begin
    if( {lout,rout}!=={shift_l,shift_r} ) fail();
end

task check(input integer l, input integer r);
    begin
        if( ^{lout,rout}===1'bx || lout<l-2 || lout>l+2 || rout<r-2 || rout>r+2 ) begin
            $display("sample %d amp %b expected %d %d got %d %d",n,amp,l,r,lout,rout);
            fail();
        end
    end
endtask

initial begin
    repeat(3) @(negedge clk);
    rst=0;
    lin=16000;
    rin=-8000;
    for(n=0;n<=1600;n=n+1) begin
        amp=n>=30 && n<1000 || n>=1100;
        repeat(250) @(negedge clk);
        case(n)
               0: check(  558, -279);
               5: check( 13622,-6811);
              10: check(16916,-8458);
              60: check(11301,-5650);
             120: check(12271,-6135);
             480: check(18548,-9274);
            1000: check(13433,-6716);
            1600: check( 7019,-3509);
        endcase
    end
    rst=1;
    repeat(2) @(negedge clk);
    check(0,0);
    rst=0;
    lin=0;
    rin=-32768;
    repeat(481*250) @(negedge clk);
    check(0,-32768);
    rst=1;
    repeat(2) @(negedge clk);
    rst=0;
    lin=32767;
    rin=0;
    repeat(481*250) @(negedge clk);
    check(32767,0);
    pass();
end

jtcps15_filter #(.SHIFT(1)) compact(
    .rst  ( rst     ),
    .clk  ( clk     ),
    .amp  ( amp     ),
    .lin  ( lin     ),
    .rin  ( rin     ),
    .lout ( shift_l ),
    .rout ( shift_r )
);

jtcps15_filter #(.SHIFT(0)) uut(
    .rst  ( rst  ),
    .clk  ( clk  ),
    .amp  ( amp  ),
    .lin  ( lin  ),
    .rin  ( rin  ),
    .lout ( lout ),
    .rout ( rout )
);

endmodule
