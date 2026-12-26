`timescale 1ns/1ps

module test;

reg clk=0, rst=1;
reg [31:0] ch=0;
reg [7:0] channel_gain=128, volume=128;
wire [31:0] mixed[0:1];
wire [1:0] peak, sample;

always #5 clk=~clk;

for(genvar i=0;i<2;i=i+1) begin : mixers
    jtframe_rcmix #(.BOOST(i),.FRACN(12'd1),.FRACM(12'd8)) uut(
        .rst    ( rst          ),
        .clk    ( clk          ),
        .mute   ( 1'b0         ),
        .ch_en  ( 6'b000001    ),
        .ch0    ( ch           ),
        .ch1(32'd0), .ch2(32'd0), .ch3(32'd0), .ch4(32'd0), .ch5(32'd0),
        .p0(30'd0), .p1(30'd0), .p2(30'd0), .p3(30'd0), .p4(30'd0), .p5(30'd0),
        .gpole  ( 15'd0        ),
        .g0     ( channel_gain ),
        .g1(8'd0), .g2(8'd0), .g3(8'd0), .g4(8'd0), .g5(8'd0),
        .gain   ( volume       ),
        .mixed  ( mixed[i]     ),
        .sample ( sample[i]    ),
        .peak   ( peak[i]      ),
        .vu     (              )
    );
end

task check(input [31:0] data, normal, boosted, input [1:0] flags);
begin
    ch=data;
    repeat(10) @(negedge sample[0]);
    if(mixed[0]!==normal || mixed[1]!==boosted || peak!==flags)
        $fatal(1,"FAIL input %h, normal %h, boosted %h, peaks %b",ch,mixed[0],mixed[1],peak);
end
endtask

initial begin
    repeat(5) @(negedge clk);
    rst=0;
    check(32'h3fff_c000,32'h3fff_c000,32'h7ffe_8000,2'b00);
    check(32'h4000_0001,32'h4000_0001,32'h7fff_0002,2'b10);
    check(32'h0001_bfff,32'h0001_bfff,32'h0002_8000,2'b10);
    volume=64;
    check(32'h0001_ffff,32'h0000_ffff,32'h0001_ffff,2'b00);
    channel_gain=192;
    check(32'h6000_0000,32'h3fff_0000,32'h7fff_0000,2'b11);
    check(32'h0000_0000,32'h0000_0000,32'h0000_0000,2'b00);
    $display("PASS");
    $finish;
end

initial #20000 $fatal(1,"FAIL timeout");
endmodule
