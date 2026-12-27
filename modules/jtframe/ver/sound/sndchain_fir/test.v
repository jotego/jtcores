`timescale 1ns / 1ps

// Stereo jtframe_sndchain with a FIR keeps left and right in place
module test;

localparam PERIOD=200;

reg clk=0, rst=1, cen=0;
reg  signed [15:0] sl, sr;
wire signed [31:0] sout;
integer cnt=0, n, errors=0;

always #10 clk=~clk;

always @(posedge clk) begin
    cnt <= cnt==PERIOD-1 ? 0 : cnt+1;
    cen <= cnt==0;
end

task check(input signed [15:0] l, input signed [15:0] r);
    reg signed [15:0] el, er;
begin
    sl = l; sr = r;
    repeat (4*PERIOD) @(posedge clk);
    el = l>>>1; er = r>>>1; // FIR gain 0.5, unit gain
    if( sout[31-:16]!==el || sout[15:0]!==er ) begin
        $display("ERROR in %d/%d: got %d/%d, expected %d/%d",
            l, r, $signed(sout[31-:16]), $signed(sout[15:0]), el, er);
        errors = errors+1;
    end
end
endtask

initial begin
    sl=0; sr=0;
    repeat (20) @(posedge clk);
    rst = 0;
    check(  1000, -2000 );
    check( -3000,  4000 );
    check(     0,  8000 );
    check(  6000,     0 );
    if( errors==0 ) $display("PASS"); else $display("FAIL");
    $finish;
end

jtframe_sndchain #(.W(16),.STEREO(1),.DCRM(0),.FIR("half.hex")) uut(
    .rst   ( rst          ),
    .clk   ( clk          ),
    .cen   ( cen          ),
    .poles ( 16'b0        ),
    .gain  ( 8'h80        ),
    .sin   ( {sl,sr}      ),
    .sout  ( sout         ),
    .peak  (              )
);
endmodule
