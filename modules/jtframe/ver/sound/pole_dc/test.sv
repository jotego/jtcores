`timescale 1ns/1ps
module test;

localparam WS=16;
localparam [14:0] A100=15'd32661;
localparam [13:0] AEQU=14'd16356, AHIP=14'd16330, BHIP=14'd16357;

reg clk=0, rst=1, sample=0;
reg signed [WS-1:0] sin=0;
wire signed [WS-1:0] low, equ, hip;
wire signed [WS  :0] high;
integer k, sum_low, sum_equ, sum_hip, sum_high;

always #1 clk=~clk;

jtframe_pole #(.WS(WS),.WA(15)) u_low(
    .rst(rst),.clk(clk),.sample(sample),.sin(sin),.a(A100),.sout(low));
jtframe_pole #(.WS(WS),.WA(14)) u_equ(
    .rst(rst),.clk(clk),.sample(sample),.sin(sin),.a(AEQU),.sout(equ));
jtframe_pole #(.WS(WS),.WA(15),.HIGHPASS(1)) u_high(
    .rst(rst),.clk(clk),.sample(sample),.sin(sin),.a(A100),.sout(high));
jtframe_hipass #(.WS(WS),.WA(14)) u_hip(
    .rst(rst),.clk(clk),.sample(sample),.sin(sin),.a(AHIP),.b(BHIP),.sout(hip));

task automatic advance(input integer count, input signed [WS-1:0] level);
begin
    repeat(count) begin
        @(negedge clk); sin=level; sample=1;
        @(negedge clk); sample=0;
        repeat(2) @(negedge clk);
    end
end
endtask

task automatic settle(input signed [WS-1:0] level);
begin
    advance(16384,level);
    if( low!==level || equ!==level || high!==0 || hip!==0 )
        $fatal(1,"FAIL level %0d: low %0d equ %0d high %0d hip %0d",level,low,equ,high,hip);
end
endtask

initial begin
    advance(4,0);
    rst=0;
    settle(0);
    settle(1);
    settle(1000);
    settle(-1000);
    settle(-1);
    settle(32767);
    settle(-32768);
    settle(0);
    sum_low=0; sum_equ=0; sum_high=0; sum_hip=0;
    for(k=0;k<16384;k=k+1) begin
        advance(1,k[5] ? -16'sd4000 : 16'sd4000);
        if( k>=8192 ) begin
            sum_low  = sum_low +low;
            sum_equ  = sum_equ +equ;
            sum_high = sum_high+high;
            sum_hip  = sum_hip +hip;
        end
    end
    sum_low  = sum_low /8192;
    sum_equ  = sum_equ /8192;
    sum_high = sum_high/8192;
    sum_hip  = sum_hip /8192;
    $display("mean of a square wave: low %0d equ %0d high %0d hip %0d",sum_low,sum_equ,sum_high,sum_hip);
    if( sum_low>1 || sum_low<-1 || sum_equ>1 || sum_equ<-1 || sum_high>1 || sum_high<-1 || sum_hip>1 || sum_hip<-1 )
        $fatal(1,"FAIL DC offset");
    $display("PASS");
    $finish;
end

endmodule
