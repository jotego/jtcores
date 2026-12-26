`timescale 1ns/1ps
module test;

reg clk=0, rst=1, cen=0;
reg signed [15:0] l, r;
reg [7:0] gain=128;
wire [31:0] filtered, bypass;
wire peak;
wire signed [15:0] left=filtered[31:16], right=filtered[15:0];

always #1 clk=~clk;

jtframe_sndchain #(.W(16),.DCRM(0),.WC(15),.HP(15'h7e5e)) uut(
    .rst(rst),.clk(clk),.cen(cen),.sin({l,r}),.sout(filtered),
    .gain(gain),.poles(30'd0),.peak(peak)
);
jtframe_sndchain #(.W(16),.DCRM(0),.WC(15)) uut_bypass(
    .rst(rst),.clk(clk),.cen(cen),.sin({l,r}),.sout(bypass),
    .gain(8'd128),.poles(30'd0),.peak()
);

task automatic advance(input integer count);
begin
    repeat(count) begin
        @(negedge clk); cen=1;
        @(negedge clk); cen=0;
        repeat(2) @(negedge clk);
    end
end
endtask

initial begin
    $dumpfile("test.lxt");
    $dumpvars(0,test);
    @(negedge clk); l=0; r=0;
    advance(4);
    rst=0;
    l=32767;
    advance(3);
    if(right!==0 || left<32000 || peak!==0) $fatal(1,"FAIL left impulse");
    advance(2048);
    if(filtered!==0 || bypass!=={l,r}) $fatal(1,"FAIL positive DC or bypass");
    l=-32768;
    r=32767;
    advance(3);
    if(left!==16'sh8000 || peak!==1 || right<32000) $fatal(1,"FAIL full swing saturation");
    advance(2048);
    if(filtered!==0 || bypass!=={l,r} || peak!==0) $fatal(1,"FAIL negative DC or bypass");
    gain=32;
    l=32767;
    r=-32768;
    advance(3);
    if(left<16000 || right> -16000 || peak!==0) $fatal(1,"FAIL clipping before attenuation");
    rst=1;
    advance(2);
    if(filtered!==0 || peak!==0) $fatal(1,"FAIL reset");
    $display("PASS");
    $finish;
end
endmodule
