`timescale 1ns/1ps
module test;
`include "test_tasks.vh"

// jts16_fd1094_ctrl: the state may only change on CMPI.L #$00ccFFFF, D0 (opcode $0C80). The same compare with any
// other destination (Gain Ground sub CPU: cmpi.l #$0000FFFF, d1 at $1FD24) must leave the state alone.

reg         clk=0, rst=1, op_n=1, dtackn=1, inta_n=1;
reg  [15:0] dec=0;
wire [ 7:0] st;
integer     errors=0;

always #10 clk=~clk;

jts16_fd1094_ctrl uut(
    .rst      ( rst     ),
    .clk      ( clk     ),
    .inta_n   ( inta_n  ),
    .op_n     ( op_n    ),
    .addr     ( 23'd0   ),
    .dec      ( dec     ),
    .gkey0    ( 8'hAA   ),
    .sup_prog ( 1'b1    ),
    .dtackn   ( dtackn  ),
    .st       ( st      )
);

task word(input [15:0] d);
    begin
        @(posedge clk) begin op_n <= 0; dec <= d; end
        repeat(2) @(posedge clk);
        dtackn <= 0;
        repeat(3) @(posedge clk);
        op_n <= 1; dtackn <= 1;
        repeat(2) @(posedge clk);
    end
endtask

task cmpil(input [15:0] op, input [31:0] imm);
    begin word(op); word(imm[31:16]); word(imm[15:0]); word(16'h4e71); end   // nop after it
endtask

task check_st(input [7:0] v, input string what);
    if( st!==v ) begin
        $display("ERROR %s: state %02X, expected %02X", what, st, v);
        errors = errors+1;
    end else $display("ok    %s: state %02X", what, st);
endtask

initial begin
    repeat(4) @(posedge clk);
    rst <= 0;
    cmpil(16'h0c80, 32'h0012FFFF); check_st(8'h12, "cmpi.l #$0012FFFF,d0 sets the state");
    cmpil(16'h0c81, 32'h0034FFFF); check_st(8'h12, "cmpi.l #$0034FFFF,d1 is ignored");
    cmpil(16'h0c81, 32'h0000FFFF); check_st(8'h12, "cmpi.l #$0000FFFF,d1 (Gain Ground $1FD24) is ignored");
    cmpil(16'h0c87, 32'h0056FFFF); check_st(8'h12, "cmpi.l #$0056FFFF,d7 is ignored");
    cmpil(16'h0c90, 32'h0078FFFF); check_st(8'h12, "cmpi.l #$0078FFFF,(a0) is ignored");
    cmpil(16'h0c80, 32'h00340000); check_st(8'h12, "cmpi.l #$00340000,d0 (low word not $FFFF) is ignored");
    cmpil(16'h0c80, 32'h0034FFFF); check_st(8'h34, "cmpi.l #$0034FFFF,d0 sets the state");
    cmpil(16'h0c80, 32'h0100FFFF); check_st(8'h00, "cmpi.l #$0100FFFF,d0 resets the state");
    if( errors==0 ) pass(); else fail();
end

initial begin
    #1000000;
    $display("timeout");
    fail();
end

endmodule
