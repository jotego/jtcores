`timescale 1ns/1ps
module test;

reg clk=0, rst=1;
wire clk48=clk, rst48=rst;
reg signed [9:0] vlm;
wire signed [10:0] psg=0;
wire signed [7:0] rdac=0;
wire signed [15:0] snd;
wire [7:0] snd_gain=8'd128 >> uut.BOOST;
wire [1:0] psg_rcen=2;
wire rdac_rcen=0, mute=0;
wire [5:0] snd_en=6'h3f;
wire [5:0] snd_vu;
wire sample, snd_peak;
always #1 clk=~clk;

`include "mixer.vh"
defparam uut.FRACN=17'd1, uut.FRACM=17'd4;

localparam integer N=15360;
localparam real TAU=6.283185307179586;
localparam real PRE=10.5;

task automatic measure(input real hz, input real pcb);
integer i;
real phase, sx, cx, sy, cy, response, db;
begin
    sx=0; cx=0; sy=0; cy=0;
    for(i=-4096;i<N;i=i+1) begin
        @(negedge sample);
        phase=TAU*hz*i/192000.0;
        vlm=$rtoi(192.0*$sin(phase));
        if(i>=0) begin
            if(snd_peak!==0 || ^snd===1'bx) $fatal(1,"FAIL invalid mixer output");
            sx=sx+$itor($signed(vlm))*$sin(phase);
            cx=cx+$itor($signed(vlm))*$cos(phase);
            sy=sy+$itor($signed(snd))*$sin(phase);
            cy=cy+$itor($signed(snd))*$cos(phase);
        end
    end
    response=PRE*$sqrt((sy*sy+cy*cy)/(sx*sx+cx*cx))*128.0/(64.0*uut.g0);
    if(!(response>0.0)) $fatal(1,"FAIL silent channel");
    db=20.0*$log10(response/pcb);
    $display("%7.1f Hz   PCB %5.3f   RTL %5.3f   error %6.3f dB",hz,pcb,response,db);
    if(!(db>=-1.0 && db<=1.0)) $fatal(1,"FAIL speech response");
end
endtask

initial begin
    $dumpfile("test.lxt");
    $dumpvars(0,vlm,snd,snd_peak);
    @(negedge clk);
    vlm=0;
    repeat(8) @(negedge clk);
    rst=0;
    if(!(uut.g1*5.6 < uut.g0 && uut.g0 < uut.g1*6.0 &&
         uut.g2*17.0 < uut.g0 && uut.g0 < uut.g2*19.0))
        $fatal(1,"FAIL VLM to PSG or DAC gain ratio");
    measure(125.0,3.2214);
    measure(200.0,4.3606);
    measure(250.0,4.7480);
    measure(337.5,5.0325);
    measure(400.0,4.9796);
    measure(625.0,4.1973);
    measure(812.5,3.5599);
    measure(1050.0,2.8342);
    measure(1650.0,1.8570);
    measure(2487.5,1.1749);
    measure(3012.5,0.9138);
    measure(3762.5,0.7206);
    $display("PASS");
    $finish;
end

initial #4000000 $fatal(1,"FAIL timeout");
endmodule
