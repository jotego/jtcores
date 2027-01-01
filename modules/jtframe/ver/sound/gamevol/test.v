`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

localparam SHORT=8, LONG=68;

reg        clk=0, ioctl_wr=0, rom=0;
reg [25:0] ioctl_addr=0;
reg [ 7:0] ioctl_dout=0, snd_vol=8'h80;
wire [7:0] gain_short, gain_long;
integer    k, game, knob, want;

always #5 clk=~clk;

task send(input [25:0] addr, input [7:0] data);
begin
    @(negedge clk);
    ioctl_addr = addr;
    ioctl_dout = data;
    ioctl_wr   = 1;
    @(negedge clk);
    ioctl_wr   = 0;
    @(negedge clk);
end
endtask

task download(input [7:0] short_vol, input [7:0] long_vol);
begin
    rom = 1;
    for( k=0; k<600; k=k+1 )
        send( k[25:0], k==SHORT-4 ? short_vol : k==LONG-4 ? long_vol : 8'h11+k[7:0] );
    rom = 0;
    repeat (4) @(negedge clk);
end
endtask

initial begin
    repeat (4) @(negedge clk);
    assert_msg(gain_short==8'h80 && gain_long==8'h80,"unity gain before the download");
    for( game=16; game<256; game=game+17 ) begin
        download(game[7:0], ~game[7:0]);
        for( knob=0; knob<256; knob=knob+5 ) begin
            snd_vol = knob[7:0];
            repeat (4) @(negedge clk);
            want = (knob*game)>>7;
            assert_msg(gain_short==(want>255 ? 8'hff : want[7:0]),"volume of a header of 8 bytes");
            want = (knob*(255-game))>>7;
            assert_msg(gain_long==(want>255 ? 8'hff : want[7:0]),"volume of a header of 68 bytes");
        end
    end
    snd_vol = 8'h80;
    send(SHORT-4, 8'h22);
    send(LONG-4,  8'h22);
    repeat (4) @(negedge clk);
    assert_msg(gain_short!=8'h22 && gain_long!=8'h22,"writes outside of the header are ignored");
    pass();
end

jtframe_gamevol #(.HEADER(SHORT)) u_short(
    .clk        ( clk               ),
    .header     ( rom && ioctl_addr<SHORT ),
    .ioctl_addr ( ioctl_addr[7:0]   ),
    .ioctl_wr   ( ioctl_wr          ),
    .ioctl_dout ( ioctl_dout        ),
    .snd_vol    ( snd_vol           ),
    .gain       ( gain_short        )
);

jtframe_gamevol #(.HEADER(LONG)) u_long(
    .clk        ( clk               ),
    .header     ( rom && ioctl_addr<LONG ),
    .ioctl_addr ( ioctl_addr[7:0]   ),
    .ioctl_wr   ( ioctl_wr          ),
    .ioctl_dout ( ioctl_dout        ),
    .snd_vol    ( snd_vol           ),
    .gain       ( gain_long         )
);

endmodule
