/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns / 1ps

// jtcus06 unit test, no ROMs needed. Checks against namco06.cpp behaviour:
// - dividers 1-7: the first edge comes on the first clock edge after the
//   control write, then the chip select (/IO) and /NMI stay low for 2^(n-1)
//   clock periods out of 2^n
// - read mode: the first /NMI pulse is suppressed, /IO is not; R/W follows
//   bit 4 from the first edge
// - divider 0 stops the wave and releases /IO and /NMI at once
// - data reads: AND of the selected chips in read mode, 0 in write mode,
//   control register with SEL=1
// - write strobes only for the selected chips and only in write mode

module test;

reg         clk = 0, rst = 1, cen = 0, sel = 0, we = 0;
reg  [ 7:0] din = 0;
reg  [ 7:0] rd0 = 8'hf3, rd1 = 8'h3f, rd2 = 8'h5a, rd3 = 8'hff;
wire [ 7:0] dout, wr_data;
wire [ 3:0] io_n, wr;
wire        nmi_n, rw;
integer     cnt = 0, errors = 0, checks = 0, n, k, t0, t1, t2;
integer     cen_n = 0;

always #10 clk = ~clk;

// clock pin: one cen every 8 clk
always @(posedge clk) begin
    cnt <= cnt==7 ? 0 : cnt+1;
    cen <= cnt==6;
    if( cen ) cen_n <= cen_n + 1;
end

task check(input cond, input [8*64-1:0] msg);
    begin
        checks = checks + 1;
        if( !cond ) begin
            errors = errors + 1;
            $display("FAIL: %0s (cen %0d)", msg, cen_n);
        end
    end
endtask

task write(input s, input [7:0] v);
    begin
        @(posedge clk); #1;
        sel = s; din = v; we = 1;
        @(posedge clk); #1;
        we = 0;
    end
endtask

// waits for the next change of a line and returns the cen count
task wait_io(input level, output integer t);
    begin
        while( io_n[0] !== level ) begin @(posedge clk); #1; end
        t = cen_n;
    end
endtask

initial begin
    repeat(4) @(posedge clk);
    rst = 0;
    check( io_n==4'hf && nmi_n, "lines idle after reset" );
    // dividers 1-7, write mode, chip 0
    for( n=1; n<8; n=n+1 ) begin
        // align the write right after a clock edge
        @(posedge cen); #1;
        write( 1, {n[2:0], 5'h01} );
        t0 = cen_n;
        wait_io( 0, t1 );
        check( t1-t0 <= 1, "first edge on the first clock edge after the write" );
        check( !nmi_n, "NMI low with the first chip select in write mode" );
        check( rw==0, "R/W low in write mode" );
        for( k=0; k<3; k=k+1 ) begin
            wait_io( 1, t2 );
            check( t2-t1 == (1<<(n-1)), "chip select low for 2^(n-1) periods" );
            check( nmi_n, "NMI released with the chip select" );
            wait_io( 0, t1 );
            check( t1-t2 == (1<<(n-1)), "chip select high for 2^(n-1) periods" );
            check( !nmi_n, "NMI low again" );
        end
        // stop while low: release at once
        write( 1, 8'h10 );
        #1;
        check( io_n==4'hf && nmi_n, "divider 0 releases /IO and /NMI at once" );
        repeat(300) @(posedge clk);
        check( io_n==4'hf && nmi_n, "no pulses while stopped" );
    end
    // read mode, divider 2, chip 0: first NMI pulse suppressed
    @(posedge cen); #1;
    write( 1, 8'h51 );
    wait_io( 0, t1 );
    check( nmi_n, "first NMI pulse suppressed in read mode" );
    check( rw==1, "R/W high in read mode" );
    wait_io( 1, t2 );
    wait_io( 0, t1 );
    check( !nmi_n, "second NMI pulse present in read mode" );
    write( 1, 8'h10 );
    // data reads
    write( 1, 8'h13 ); sel = 0; #1;
    check( dout==(rd0&rd1), "read mode: AND of chips 0 and 1" );
    write( 1, 8'h17 ); sel = 0; #1;
    check( dout==(rd0&rd1&rd2), "read mode: AND of chips 0, 1 and 2" );
    write( 1, 8'h18 ); sel = 0; #1;
    check( dout==rd3, "read mode: chip 3 alone" );
    write( 1, 8'h03 ); sel = 0; #1;
    check( dout==0, "write mode: data reads give 0" );
    sel = 1; #1;
    check( dout==8'h03, "SEL=1 reads the control register" );
    // write strobes
    write( 1, 8'h0b );
    @(posedge clk); #1;
    sel = 0; din = 8'ha5; we = 1; #1;
    check( wr==4'b1011 && wr_data==8'ha5, "write strobes for chips 0, 1 and 3" );
    @(posedge clk); #1; we = 0; #1;
    check( wr==0, "strobe lasts one clock" );
    write( 1, 8'h1b );
    @(posedge clk); #1;
    sel = 0; we = 1; #1;
    check( wr==0, "no write strobes in read mode" );
    @(posedge clk); #1; we = 0;
    $display("%0d checks, %0d errors", checks, errors);
    if( errors==0 ) $display("PASS"); else $display("FAIL");
    $finish;
end

jtcus06 uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .sel        ( sel       ),
    .we         ( we        ),
    .din        ( din       ),
    .dout       ( dout      ),
    .nmi_n      ( nmi_n     ),
    .io_n       ( io_n      ),
    .rw         ( rw        ),
    .wr_data    ( wr_data   ),
    .wr         ( wr        ),
    .rd0        ( rd0       ),
    .rd1        ( rd1       ),
    .rd2        ( rd2       ),
    .rd3        ( rd3       )
);

endmodule
