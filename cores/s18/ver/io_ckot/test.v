`timescale 1ns/1ps
module test;
`include "test_tasks.vh"

// jts18_io: CKOT gives one pulse every 4, 8, 16 or 2 cen for CNT bits 7-6 = 0, 1, 2, 3, one clk wide and on a cen
// clock. With cen low it stays low. Reset clears CNT (aux0-2 low).

reg         clk=0, rst=1, cen=0, we=0;
reg  [ 5:0] addr=0;
reg  [ 7:0] din=0;
wire [ 7:0] dout, st_dout;
wire        aux0, aux1, aux2, ckot;
integer     errors=0, ncen=0, last=0, period=0, pulses=0, bad=0;

always #5 clk=~clk;

always @(posedge clk) begin
    cen <= $random%6==0;
end

jts18_io uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .addr       ( addr      ),
    .din        ( din       ),
    .dout       ( dout      ),
    .we         ( we        ),
    .pa_i       ( 8'h00     ),
    .pb_i       ( 8'h00     ),
    .pc_i       ( 8'h00     ),
    .pd_i       ( 8'h00     ),
    .pe_i       ( 8'h00     ),
    .pf_i       ( 8'h00     ),
    .pg_i       ( 8'h00     ),
    .ph_i       ( 8'h00     ),
    .pa_o       (           ),
    .pb_o       (           ),
    .pc_o       (           ),
    .pd_o       (           ),
    .pe_o       (           ),
    .pf_o       (           ),
    .pg_o       (           ),
    .ph_o       (           ),
    .aux0       ( aux0      ),
    .aux1       ( aux1      ),
    .aux2       ( aux2      ),
    .ckot       ( ckot      ),
    .debug_bus  ( 8'h00     ),
    .st_dout    ( st_dout   )
);

reg cen_l=0;
always @(posedge clk) begin
    cen_l <= cen;
    if( cen_l ) ncen <= ncen+1;
    if( ckot ) begin
        if( !cen_l ) bad <= bad+1;
        period <= ncen+(cen_l?1:0)-last;
        last   <= ncen+(cen_l?1:0);
        pulses <= pulses+1;
    end
end

task wr_cnt(input [7:0] d);
    begin
        @(posedge clk) begin addr <= 6'h0e; din <= d; we <= 1; end
        @(posedge clk) we <= 0;
    end
endtask

task check_div(input [1:0] mode, input integer div);
    integer p0;
    begin
        wr_cnt({mode,6'd0});
        wait(pulses>2);
        p0 = pulses;
        wait(pulses==p0+20);
        @(posedge clk);
        if( period!=div ) begin
            $display("ERROR CNT[7:6]=%0d: one pulse every %0d cen, expected %0d", mode, period, div);
            errors=errors+1;
        end else $display("ok    CNT[7:6]=%0d: one pulse every %0d cen", mode, period);
        pulses = 0;
    end
endtask

task check(input test, input string what);
    if( !test ) begin
        $display("ERROR %s", what);
        errors=errors+1;
    end else $display("ok    %s", what);
endtask

initial begin
    repeat(4) @(posedge clk);
    rst <= 0;
    check_div(2'd0, 4);
    check_div(2'd1, 8);
    check_div(2'd2, 16);
    check_div(2'd3, 2);
    check(bad==0, "ckot only on cen clocks");
    wr_cnt(8'h07);
    @(posedge clk);
    check({aux2,aux1,aux0}==3'b111, "CNT=$07: aux0-2 high");
    @(posedge clk) rst <= 1;
    @(posedge clk) rst <= 0;
    @(posedge clk);
    check({aux2,aux1,aux0}==3'b000, "reset clears CNT");
    if( errors==0 ) pass(); else fail();
end

initial begin
    #2000000;
    $display("timeout");
    fail();
end

endmodule
