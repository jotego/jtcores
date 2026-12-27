`timescale 1ns / 1ps

module test;

`include "test_tasks.vh"

localparam PERIOD=131, LEN=600;

reg clk=0, rst=1, sample=0;
integer scnt=0, n=0, k, errors=0;
reg signed [15:0] xl, xr, sl, sr, ll;
wire signed [15:0] al, ar, satl, satr, lpl, lpr;
reg signed [15:0] c_asym[0:511], c_sat[0:511], c_lp[0:511];
reg signed [15:0] hl[0:LEN-1], hr[0:LEN-1], hs[0:LEN-1], hp[0:LEN-1];
real lp_dc, lp_peak;

always #10.417 clk=~clk;

initial begin
    $dumpfile("test.lxt");
    $dumpvars;
    $dumpon;
    $readmemh("asym.hex", c_asym);
    $readmemh("sat.hex",  c_sat );
    $readmemh("lp8k.hex", c_lp  );
end

function signed [15:0] model;
    input integer which, at;
    reg signed [63:0] acc;
    reg signed [15:0] c, x;
    integer j;
    begin
        acc = 0;
        for( j=0; j<127; j=j+1 ) if( at-j>=0 ) begin
            case( which )
                0: begin c=c_asym[j]; x=hl[at-j]; end
                1: begin c=c_asym[j]; x=hr[at-j]; end
                2: begin c=c_sat[j];  x=hs[at-j]; end
                default: begin c=c_lp[j]; x=hp[at-j]; end
            endcase
            acc = acc + c*x;
        end
        acc = acc >>> 15;
        model = acc > 32767 ? 16'sh7fff : acc < -32768 ? -16'sh8000 : acc[15:0];
    end
endfunction

task check;
    input signed [15:0] got, exp;
    input [8*8-1:0] name;
    begin
        if( got!==exp ) begin
            if( errors<10 ) $display("%0s sample %0d: %0d, expected %0d", name, n-2, got, exp);
            errors = errors+1;
        end
    end
endtask

always @(negedge clk) begin
    if( rst ) begin
        scnt <= 0;
    end else begin
        scnt   <= scnt==PERIOD-1 ? 0 : scnt+1;
        sample <= scnt==PERIOD-1;
    end
end

always @(posedge clk) if( sample ) begin
    if( n>1 ) begin
        check( al,   model(0,n-2), "asym L" );
        check( ar,   model(1,n-2), "asym R" );
        check( satl, model(2,n-2), "sat"    );
        check( lpl,  model(3,n-2), "lp"     );
        check( lpr,  -16'sd0,      "lp R"   );
    end
    if( n==LEN ) begin
        $display("lowpass: DC %0.3f dB, 12 kHz %0.1f dB", 20*$log10(lp_dc/16384.0), 20*$log10(lp_peak/16384.0));
        assert_msg( errors==0, "outputs differ from the convolution" );
        assert_msg( lp_dc>16384*0.995 && lp_dc<16384*1.001, "the 8 kHz lowpass is not 0 dB at DC" );
        assert_msg( lp_peak<16384*0.01, "the 8 kHz lowpass does not reject 12 kHz" );
        pass();
    end
end

always @(negedge clk) if( scnt==PERIOD-1 && !rst ) begin
    xl = $random & 16'h7fff; xl = xl - 16'sh4000;
    xr = $random & 16'h7fff; xr = xr - 16'sh4000;
    sl = n[3] ? 16'sh7fff : -16'sh8000;
    ll = n<300 ? 16'sd16384 : $rtoi(16384.0*$sin(2*3.14159265358979*12000.0*n/192000.0));
    hl[n] = xl; hr[n] = xr; hs[n] = sl; hp[n] = ll;
    if( n==290 ) lp_dc = lpl;
    if( n>=450 && n<LEN && ($itor(lpl)>lp_peak || n==450) ) lp_peak = lpl;
    n = n+1;
end

initial begin
    lp_peak = 0;
    #100 rst = 0;
end

jtframe_fir #(.COEFFS("asym.hex")) uut(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .sample ( sample    ),
    .l_in   ( xl        ),
    .r_in   ( xr        ),
    .l_out  ( al        ),
    .r_out  ( ar        )
);

jtframe_fir #(.COEFFS("sat.hex")) uut_sat(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .sample ( sample    ),
    .l_in   ( sl        ),
    .r_in   ( sl        ),
    .l_out  ( satl      ),
    .r_out  ( satr      )
);

jtframe_fir #(.COEFFS("lp8k.hex")) uut_lp(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .sample ( sample    ),
    .l_in   ( ll        ),
    .r_in   ( 16'd0     ),
    .l_out  ( lpl       ),
    .r_out  ( lpr       )
);

endmodule
