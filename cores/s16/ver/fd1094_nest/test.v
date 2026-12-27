`timescale 1ns/1ps
module test;
`include "test_tasks.vh"

// jts16_fd1094_ctrl: IRQ mode with nested interrupts. Super Masters Golf (System 24) CPU B can take the vblank
// IRQ (level 4) inside its level-3 timer handler. Both handlers are encrypted for the IRQ state, so IRQ mode must
// last until the RTE of the outermost handler, not the first RTE.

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
    .gkey0    ( 8'h50   ),
    .sup_prog ( 1'b1    ),
    .dtackn   ( dtackn  ),
    .st       ( st      )
);

// one opcode fetch, DTACK held for several clocks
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

task cmpil(input [31:0] imm);
    begin word(16'h0c80); word(imm[31:16]); word(imm[15:0]); word(16'h4e71); end   // nop after it
endtask

// one interrupt acknowledge cycle, several clocks long
task iack;
    begin
        @(posedge clk) inta_n <= 0;
        repeat(6) @(posedge clk);
        inta_n <= 1;
        repeat(2) @(posedge clk);
    end
endtask

task check_st(input [7:0] v, input string what);
    if( st!==v ) begin
        $display("ERROR %s: state %02X, expected %02X", what, st, v);
        errors = errors+1;
    end else $display("ok    %s: state %02X", what, st);
endtask

localparam [15:0] RTE=16'h4e73;

initial begin
    repeat(4) @(posedge clk);
    rst <= 0;
    cmpil(32'h0067FFFF); check_st(8'h67, "cmpi.l #$0067FFFF,d0 sets the state");
    // a single interrupt
    iack;                check_st(8'h50, "irq");
    word(16'h1234);      check_st(8'h50, "irq handler");
    word(RTE);           check_st(8'h67, "rte");
    // level 3, then level 4 inside it
    iack;                check_st(8'h50, "outer irq");
    word(16'h48e7);
    iack;                check_st(8'h50, "nested irq");
    word(RTE);           check_st(8'h50, "inner rte keeps irq mode");
    word(16'h4cdf);      check_st(8'h50, "rest of the outer handler");
    word(RTE);           check_st(8'h67, "outer rte");
    // an RTE outside IRQ mode changes nothing
    word(RTE);           check_st(8'h67, "rte outside irq mode");
    iack;                check_st(8'h50, "irq after it");
    word(RTE);           check_st(8'h67, "its rte");
    // state codes: enter and leave IRQ mode
    cmpil(32'h0200FFFF); check_st(8'h50, "cmpi.l #$0200FFFF,d0 enters irq mode");
    word(RTE);           check_st(8'h67, "rte after enter");
    iack; iack;          check_st(8'h50, "two irqs");
    cmpil(32'h0300FFFF); check_st(8'h67, "cmpi.l #$0300FFFF,d0 leaves irq mode at any depth");
    word(RTE);           check_st(8'h67, "rte after leave");
    // state code reset
    iack; iack;
    cmpil(32'h0100FFFF); check_st(8'h00, "cmpi.l #$0100FFFF,d0 resets state and irq mode");
    if( errors==0 ) pass(); else fail();
end

initial begin
    #1000000;
    $display("timeout");
    fail();
end

endmodule
