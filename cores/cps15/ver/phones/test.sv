`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

reg clk=0, rst=1, enable=0;
reg signed [15:0] lin=0, rin=0;
wire signed [15:0] lout, rout;
reg [31:0] taps[0:63];
integer l[0:63], r[0:63], i, n;
longint a,b;

always #5 clk=~clk;

function signed [15:0] clip(input longint x);
    clip = x>32767 ? 32767 : x< -32768 ? -32768 : x;
endfunction

initial begin
    $readmemh("jtcps15_phones.hex",taps);
    assert_msg(taps[13]==32'h6d1dfb55,"Near response");
    assert_msg(taps[19]==32'hf57a1ea1,"Far response");
    repeat(2) begin
        rst=1;
        repeat(3) @(negedge clk);
        rst=0;
        for(i=0;i<64;i=i+1) begin
            l[i]=0;
            r[i]=0;
        end
        for(n=0;n<150;n=n+1) begin
            for(i=63;i>0;i=i-1) begin
                l[i]=l[i-1];
                r[i]=r[i-1];
            end
            lin=n==0 ? 32767 : n<64 ? 0 : $random;
            rin=n<64 ? 0 : $random;
            l[0]=lin;
            r[0]=rin;
            enable=0;
            @(negedge clk);
            assert_msg(lout===lin && rout===rin,"Bypass");
            enable=1;
            a=16384;
            b=16384;
            for(i=0;i<64;i=i+1) begin
                a=a+l[i]*$signed(taps[i][31:16])+r[i]*$signed(taps[i][15:0]);
                b=b+r[i]*$signed(taps[i][31:16])+l[i]*$signed(taps[i][15:0]);
            end
            repeat(1999) @(negedge clk);
            assert_msg(lout===clip(a>>>15) && rout===clip(b>>>15),"FIR");
        end
    end
    pass();
end

jtcps15_phones uut(.*);

endmodule
