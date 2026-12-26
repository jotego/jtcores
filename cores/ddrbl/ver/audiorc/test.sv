`timescale 1ns/1ps
module test;

reg clk=0, rst=1;
wire clk48=clk, rst48=rst;
wire signed [15:0] fm=0;
wire signed [15:0] snd;
wire [7:0] psga=0, psgb=0, psgc=0, snd_vol=128;
wire psga_rcen=0, psgb_rcen=0, psgc_rcen=0, mute=0;
wire [5:0] snd_en=6'b010000;
wire [5:0] snd_vu;
wire sample, snd_peak;
reg signed [9:0] vlm;
always #1 clk=~clk;

`include "mixer.vh"
defparam uut.FRACN=17'd1, uut.FRACM=17'd4;

localparam integer N=15360;
localparam real TAU=6.283185307179586;
localparam real PRE=4.83;
integer i, errors=0;
real phase, sx, cx, sy, cy, response, db;

task automatic measure(input real hz, input real pcb);
begin
    sx=0; cx=0; sy=0; cy=0;
    for(i=-2048;i<N;i=i+1) begin
        @(negedge sample);
        phase=TAU*hz*i/192000.0;
        vlm=$rtoi(384.0*$sin(phase));
        if(i>=0) begin
            if(snd_peak!==0 || ^snd===1'bx) $fatal(1,"FAIL invalid mixer output");
            sx=sx+$itor($signed(vlm))*$sin(phase);
            cx=cx+$itor($signed(vlm))*$cos(phase);
            sy=sy+$itor($signed(snd))*$sin(phase);
            cy=cy+$itor($signed(snd))*$cos(phase);
        end
    end
    response=PRE*$sqrt((sy*sy+cy*cy)/(sx*sx+cx*cx))/64.0;
    if(!(response>0.0)) $fatal(1,"FAIL silent channel");
    db=20.0*$log10(response/pcb);
    $display("%7.1f Hz   PCB %5.3f   RTL %5.3f   error %6.3f dB",hz,pcb,response,db);
    if(!(db>=-1.0 && db<=1.0)) errors=errors+1;
end
endtask

initial begin
    $dumpfile("test.lxt");
    $dumpvars(0,vlm,snd,snd_peak);
    @(negedge clk); vlm=0;
    repeat(8) @(negedge clk);
    rst=0;
    measure(162.5,1.613);
    measure(325.0,2.132);
    measure(375.0,2.123);
    measure(487.5,2.053);
    measure(812.5,1.585);
    measure(975.0,1.372);
    measure(1300.0,1.089);
    measure(1837.5,0.824);
    measure(2775.0,0.528);
    measure(3150.0,0.509);
    if(errors!=0) $fatal(1,"FAIL %0d frequencies outside tolerance",errors);
    $display("PASS");
    $finish;
end

initial #3000000 $fatal(1,"FAIL timeout");
endmodule
