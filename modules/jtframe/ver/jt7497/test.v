/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

`timescale 1ns/1ps

// jt7497 checks:
//  - all 64 rates: number of pulses in 64 clocks and the exact pulse pattern
//    of the TI logic diagram (independent model below)
//  - the TI function table: rates 1, 2, 4, 8, 16, 32, 63 and 40 (B5+B3)
//  - strobe, enable input, unity/cascade, enable output and clear
//  - two chips in cascade (12-bit rate, TI application): pulse count

module test;

reg        clk=0, rst=1, cen=0, clr=0, en_n=0, strb_n=0, unity=1;
reg  [5:0] rate=0;
wire       z_n, y, en_o_n;
wire [5:0] cnt;
// cascade: high chip (rate_h) clocks every period, low chip (rate_l) only
// counts when the high chip is at 63
reg  [5:0] rate_h=0, rate_l=0;
wire       zh_n, zl_n, yh, yl, eoh_n, eol_n;
wire [5:0] cnth, cntl;
integer    i, k, pulses, errors=0, model;

always #5 clk=~clk;

function ref_pulse(input [5:0] c, input [5:0] m);
    integer j;
    begin
        ref_pulse = 0;
        // lowest zero bit of c
        for( j=5; j>=0; j=j-1 ) if( !c[j] ) model = j;
        if( c!=6'h3f ) ref_pulse = m[5-model];
    end
endfunction

jt7497 uut(
    .rst    ( rst    ),
    .clk    ( clk    ),
    .cen    ( cen    ),
    .clr    ( clr    ),
    .en_n   ( en_n   ),
    .strb_n ( strb_n ),
    .unity  ( unity  ),
    .rate   ( rate   ),
    .z_n    ( z_n    ),
    .y      ( y      ),
    .en_o_n ( en_o_n ),
    .cnt    ( cnt    )
);

jt7497 uut_h(
    .rst    ( rst    ),
    .clk    ( clk    ),
    .cen    ( cen    ),
    .clr    ( clr    ),
    .en_n   ( 1'b0   ),
    .strb_n ( 1'b0   ),
    .unity  ( 1'b1   ),
    .rate   ( rate_h ),
    .z_n    ( zh_n   ),
    .y      ( yh     ),
    .en_o_n ( eoh_n  ),
    .cnt    ( cnth   )
);

// TI cascade: enable output of the first chip drives enable and strobe of
// the second; the Z output of the first drives unity/cascade of the second
// and the 12-bit result is taken from Y of the second
jt7497 uut_l(
    .rst    ( rst    ),
    .clk    ( clk    ),
    .cen    ( cen    ),
    .clr    ( clr    ),
    .en_n   ( eoh_n  ),
    .strb_n ( eoh_n  ),
    .unity  ( zh_n   ),
    .rate   ( rate_l ),
    .z_n    ( zl_n   ),
    .y      ( yl     ),
    .en_o_n ( eol_n  ),
    .cnt    ( cntl   )
);

task tick; begin
    @(posedge clk) cen <= 1;
    @(posedge clk) cen <= 0;
end endtask

task do_clear; begin
    @(posedge clk) clr <= 1;
    @(posedge clk) clr <= 0;
end endtask

task check(input cond, input [8*48-1:0] msg); begin
    if( !cond ) begin
        errors = errors+1;
        if( errors<20 ) $display("FAIL: %0s (rate=%0d cnt=%0d)", msg, rate, cnt);
    end
end endtask

task count_rate(input [5:0] m, output integer n); begin
    rate = m;
    do_clear;
    n = 0;
    for( k=0; k<64; k=k+1 ) begin
        @(negedge clk);
        check( cnt==k[5:0], "counter sequence" );
        check( z_n == !ref_pulse(cnt,m), "pulse pattern" );
        check( y == !z_n, "Y output" );
        check( en_o_n == !(k==63), "enable output" );
        if( !z_n ) n = n+1;
        tick;
    end
end endtask

initial begin
    repeat(4) @(posedge clk);
    rst <= 0;
    // all rates
    for( i=0; i<64; i=i+1 ) begin
        count_rate( i[5:0], pulses );
        check( pulses==i, "pulses per 64 clocks" );
    end
    // TI function table entries
    count_rate( 6'd40, pulses ); check( pulses==40, "table: B5+B3 = 40" );
    count_rate( 6'd0,  pulses ); check( pulses==0 && z_n, "table: rate 0, Z high" );
    // strobe inhibits the output, not the counter
    rate = 6'h3f; do_clear; strb_n = 1;
    for( k=0; k<64; k=k+1 ) begin
        @(negedge clk) check( z_n, "strobe high inhibits Z" );
        tick;
    end
    @(negedge clk) check( cnt==0, "counter runs with strobe high" );
    strb_n = 0;
    // enable input stops the counter
    do_clear; en_n = 1;
    repeat(10) tick;
    @(negedge clk) check( cnt==0, "enable high holds the counter" );
    check( en_o_n, "enable output high while enable_in is high" );
    en_n = 0;
    // unity/cascade low forces Y high
    unity = 0; rate = 6'h3f; do_clear;
    for( k=0; k<64; k=k+1 ) begin
        @(negedge clk) check( y, "unity low keeps Y high" );
        tick;
    end
    unity = 1;
    // clear in the middle of the sequence
    repeat(17) tick;
    do_clear;
    @(negedge clk) check( cnt==0, "clear" );
    // cascade, 12-bit rate M = rate_h*64 + rate_l, in 4096 clocks.
    // Y of the second chip is the inverted output: count its high periods
    for( i=0; i<6; i=i+1 ) begin
        case(i)
            0: begin rate_h=6'd0;  rate_l=6'd1;  end
            1: begin rate_h=6'd1;  rate_l=6'd0;  end
            2: begin rate_h=6'd63; rate_l=6'd63; end
            3: begin rate_h=6'd21; rate_l=6'd42; end
            4: begin rate_h=6'd32; rate_l=6'd5;  end
            default: begin rate_h=6'd7; rate_l=6'd60; end
        endcase
        do_clear;
        pulses = 0;
        for( k=0; k<4096; k=k+1 ) begin
            @(negedge clk) if( yl ) pulses = pulses+1;
            tick;
        end
        check( pulses == rate_h*64+rate_l, "cascade 12-bit rate" );
        if( pulses != rate_h*64+rate_l ) $display("cascade %0d %0d gave %0d", rate_h, rate_l, pulses);
    end
    if( errors==0 ) $display("PASS"); else $display("FAIL: %0d errors", errors);
    $finish;
end

endmodule
