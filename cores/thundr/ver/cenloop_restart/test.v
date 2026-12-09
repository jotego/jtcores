`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

localparam PULSES=40, N=40, FIRST=37;

reg  clk=0;
reg  [N:0] rst={(N+1){1'b1}};
wire [3:0] cen[0:N];
integer cnt[0:N], np[0:N], seq[0:N][0:PULSES-1];
integer i, k, done;

always #10.17 clk=~clk;

genvar g;
generate for( g=0; g<=N; g=g+1 ) begin : uut
    initial begin cnt[g]=0; np[g]=0; end
    always @(posedge clk) begin
        if( rst[g] ) cnt[g] <= 0; else cnt[g] <= cnt[g]+1;
        if( !rst[g] && |cen[g] && np[g]<PULSES ) begin
            seq[g][np[g]] = cnt[g]*16+cen[g];
            np[g] = np[g]+1;
        end
    end

    jtthundr_cenloop #(.FCLK(49152)) u(
        .rst        ( rst[g]    ),
        .clk        ( clk       ),
        .busy       ( 2'd0      ),
        .cen_main   ( cen[g][0] ),
        .cen_sub    ( cen[g][1] ),
        .cen_mcu    ( cen[g][2] ),
        .mcu_seln   ( cen[g][3] ),
        .fave       (           ),
        .fworst     (           )
    );
end endgenerate

initial begin
    repeat(FIRST) @(posedge clk);
    for( k=0; k<=N; k=k+1 ) begin
        rst[k] <= 0;
        @(posedge clk);
    end
    done = 0;
    while( !done ) begin
        @(posedge clk);
        done = 1;
        for( k=0; k<=N; k=k+1 ) if( np[k]<PULSES ) done = 0;
    end
    for( k=1; k<=N; k=k+1 )
        for( i=0; i<PULSES; i=i+1 )
            assert_msg( seq[k][i]==seq[0][i], "CPU clock enables depend on the reset release time" );
    pass();
end

initial begin
    #400000 fail();
end

initial begin
    $dumpfile("test.lxt");
    $dumpvars;
    $dumpon;
end

endmodule
