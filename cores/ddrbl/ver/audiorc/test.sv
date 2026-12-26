`timescale 1ns/1ps
module test;

reg clk=0, rst=1;
wire clk48=clk, rst48=rst;
reg signed [15:0] fm;
wire signed [15:0] snd;
reg [7:0] psga, psgb, psgc;
wire [7:0] snd_vol=128;
wire psga_rcen=0, psgb_rcen=0, psgc_rcen=0, mute=0;
reg [5:0] snd_en=0;
wire [5:0] snd_vu;
wire sample, snd_peak;
reg signed [9:0] vlm;
always #1 clk=~clk;

`include "mixer.vh"
defparam uut.FRACN=17'd1, uut.FRACM=17'd4;

localparam integer N=15360;
localparam real TAU=6.283185307179586;
localparam real PRE=4.83;
localparam real VOLTS_PER_COUNT=0.000356114;
localparam integer FM=0, PSG_A=1, PSG_B=2, PSG_C=3, VLM=4;
integer errors=0;

task automatic measure(input integer channel, input real hz, input integer level, input real pcb);
integer i, settle;
real phase, sx, cx, sy, cy, response, db, tolerance;
reg [7:0] square;
begin
    sx=0; cx=0; sy=0; cy=0;
    snd_en=6'b1 << channel;
    settle=channel==VLM || channel==FM ? 2048 : 12288;
    tolerance=channel==VLM ? 1.0 : 0.5;
    for(i=-settle;i<N;i=i+1) begin
        @(negedge sample);
        phase=TAU*hz*i/192000.0;
        vlm=channel==VLM ? $rtoi(level*$sin(phase)) : 0;
        fm=channel==FM ? $rtoi(level*$sin(phase)) : 0;
        square=$sin(phase)>=0 ? level[7:0] : 0;
        psga=channel==PSG_A ? square : 0;
        psgb=channel==PSG_B ? square : 0;
        psgc=channel==PSG_C ? square : 0;
        if(i>=0) begin
            if(snd_peak!==0 || ^snd===1'bx) $fatal(1,"FAIL invalid mixer output");
            sx=sx+$itor($signed(vlm))*$sin(phase);
            cx=cx+$itor($signed(vlm))*$cos(phase);
            sy=sy+$itor($signed(snd))*$sin(phase);
            cy=cy+$itor($signed(snd))*$cos(phase);
        end
    end
    if(channel==VLM)
        response=PRE*$sqrt((sy*sy+cy*cy)/(sx*sx+cx*cx))/64.0;
    else
        response=VOLTS_PER_COUNT*4.0*$sqrt(sy*sy+cy*cy)/N;
    if(!(response>0.0)) $fatal(1,"FAIL silent channel");
    db=20.0*$log10(response/pcb);
    $display("channel %0d %7.1f Hz   PCB %5.3f   RTL %5.3f   error %6.3f dB",channel,hz,pcb,response,db);
    if(!(db>=-tolerance && db<=tolerance)) errors=errors+1;
end
endtask

initial begin
    $dumpfile("test.lxt");
    $dumpvars(0,vlm,snd,snd_peak);
    @(negedge clk);
    vlm=0; fm=0; psga=0; psgb=0; psgc=0;
    repeat(8) @(negedge clk);
    rst=0;
    measure(VLM,162.5,384,1.613);
    measure(VLM,325.0,384,2.132);
    measure(VLM,375.0,384,2.123);
    measure(VLM,487.5,384,2.053);
    measure(VLM,812.5,384,1.585);
    measure(VLM,975.0,384,1.372);
    measure(VLM,1300.0,384,1.089);
    measure(VLM,1837.5,384,0.824);
    measure(VLM,2775.0,384,0.528);
    measure(VLM,3150.0,384,0.509);
    measure(FM,497.64,8168,0.58878);
    measure(FM,497.64,32672,2.33087);
    measure(PSG_A,499.38,255,0.45169);
    measure(PSG_B,499.38,255,0.44860);
    measure(PSG_C,499.38,255,0.45331);
    if(errors!=0) $fatal(1,"FAIL %0d frequencies outside tolerance",errors);
    $display("PASS");
    $finish;
end

initial #4000000 $fatal(1,"FAIL timeout");
endmodule
